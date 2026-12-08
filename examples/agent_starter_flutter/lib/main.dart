import 'dart:async';

import 'package:flutter/material.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:onesay_flutter/onesay_flutter.dart';

/// Flutter starter modeled on `livekit-examples/agent-starter-flutter`.
///
/// Composes unmodified upstream `livekit_client` [Room] directly with [OneSayTokenSource],
/// [OneSayConsentObserver], and RFC 8628 hardware companion QR pairing.
///
/// Audio session routing and hardware echo cancellation on iOS and Android are owned
/// exclusively by stock `livekit_client` — never install `audio_session` or mutate
/// native `AVAudioSession` / Android `AudioManager` modes directly.
void main() {
  runApp(const OneSayAgentStarterApp());
}

/// Resolves an optional custom Control API base URL without silently falling back to Production.
OneSayEnvironment resolveStarterEnvironment(String rawUrl) {
  final String trimmed = rawUrl.trim();
  if (trimmed.isEmpty) {
    return OneSayEnvironment.production;
  }
  return OneSayEnvironment.custom(trimmed);
}

final class OneSayAgentStarterApp extends StatelessWidget {
  const OneSayAgentStarterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OneSay Flutter Agent Starter',
      theme: ThemeData(
        colorSchemeSeed: Colors.blue,
        useMaterial3: true,
      ),
      home: const _StarterHomePage(),
    );
  }
}

final class _StarterHomePage extends StatefulWidget {
  const _StarterHomePage();

  @override
  State<_StarterHomePage> createState() => _StarterHomePageState();
}

final class _StarterHomePageState extends State<_StarterHomePage> {
  final TextEditingController _customEndpointController = TextEditingController();
  int _selectedIndex = 0;

  @override
  void dispose() {
    _customEndpointController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('OneSay Flutter Starter'),
      ),
      body: IndexedStack(
        index: _selectedIndex,
        children: <Widget>[
          VoiceAgentCallTab(customEndpointController: _customEndpointController),
          HardwarePairingTab(customEndpointController: _customEndpointController),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (int idx) => setState(() => _selectedIndex = idx),
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.mic_outlined),
            selectedIcon: Icon(Icons.mic),
            label: 'Voice Agent',
          ),
          NavigationDestination(
            icon: Icon(Icons.qr_code_scanner_outlined),
            selectedIcon: Icon(Icons.qr_code_scanner),
            label: 'Pair Hardware',
          ),
        ],
      ),
    );
  }
}

final class VoiceAgentCallTab extends StatefulWidget {
  const VoiceAgentCallTab({
    super.key,
    required this.customEndpointController,
  });

  final TextEditingController customEndpointController;

  @override
  State<VoiceAgentCallTab> createState() => _VoiceAgentCallTabState();
}

final class _VoiceAgentCallTabState extends State<VoiceAgentCallTab> {
  final TextEditingController _joinSecretController = TextEditingController();
  final TextEditingController _displayNameController = TextEditingController(text: 'Flutter Visitor');

  bool _allowContentDelivery = false;
  bool _isConnecting = false;
  bool _micEnabled = true;
  VisitorContentConsentState _consentState = VisitorContentConsentState.denied;
  int _consentEpoch = 0;
  String? _statusMessage;
  String? _errorMessage;

  // Exposed stock LiveKit Room directly (never wrapped or hidden in a OneSay class).
  Room? activeRoom;
  OneSayTokenSource? _tokenSource;
  OneSayConsentStateMachine? _consentStateMachine;
  OneSayConsentObserver? _consentObserver;
  StreamSubscription<OneSayVisitorConsentSnapshot>? _consentSub;
  EventsListener<RoomEvent>? _roomEvents;

  @override
  void dispose() {
    unawaited(_cleanupCall());
    _joinSecretController.dispose();
    _displayNameController.dispose();
    super.dispose();
  }

  Future<void> _startCall() async {
    if (_isConnecting || activeRoom != null) return;
    setState(() {
      _isConnecting = true;
      _errorMessage = null;
      _statusMessage = 'Admitting via OneSay Control API...';
    });

    OneSayConsentStateMachine? pendingConsentSm;
    OneSayTokenSource? pendingTokenSource;
    Room? pendingRoom;
    OneSayConsentObserver? pendingObserver;
    EventsListener<RoomEvent>? pendingListener;
    StreamSubscription<OneSayVisitorConsentSnapshot>? pendingSub;

    try {
      final OneSayEnvironment environment = resolveStarterEnvironment(
        widget.customEndpointController.text,
      );

      // Allocate a fresh OneSayTokenSource, consent state machine, and stock LiveKit Room per call.
      final OneSayConsentStateMachine consentSm = OneSayConsentStateMachine();
      pendingConsentSm = consentSm;
      final OneSayTokenSource tokenSource = OneSayTokenSource.guest(
        environment: environment,
        joinSecret: _joinSecretController.text.trim(),
        displayName: _displayNameController.text.trim(),
        visitorContentConsent: VisitorContentConsentDecisionInput(
          decision: _allowContentDelivery ? 'granted' : 'denied',
        ),
        consentStateMachine: consentSm,
      );
      pendingTokenSource = tokenSource;

      final OneSayTokenResponse credentials = await tokenSource.fetchCredentials();
      final Room room = Room(
        roomOptions: const RoomOptions(
          adaptiveStream: true,
          dynacast: true,
        ),
      );
      pendingRoom = room;

      final OneSayConsentObserver observer = OneSayConsentObserver.fromTokenSource(
        stateMachine: consentSm,
        tokenSource: tokenSource,
      );
      pendingObserver = observer;
      await observer.attach(room);

      final EventsListener<RoomEvent> listener = room.createListener()
        ..on<RoomDisconnectedEvent>((RoomDisconnectedEvent event) {
          if (!mounted) return;
          setState(() {
            _statusMessage = 'Disconnected (${event.reason?.name ?? 'closed'})';
          });
        });
      pendingListener = listener;

      final StreamSubscription<OneSayVisitorConsentSnapshot> sub = consentSm.updates.listen(
        (OneSayVisitorConsentSnapshot snapshot) {
          if (!mounted) return;
          setState(() {
            _consentState = snapshot.state;
            _consentEpoch = snapshot.epoch;
          });
        },
      );
      pendingSub = sub;

      activeRoom = room;
      _tokenSource = tokenSource;
      _consentStateMachine = consentSm;
      _consentObserver = observer;
      _consentSub = sub;
      _roomEvents = listener;
      pendingRoom = null;
      pendingTokenSource = null;
      pendingConsentSm = null;
      pendingObserver = null;
      pendingSub = null;
      pendingListener = null;

      // Connect stock LiveKit Room directly with zero blanket outer timeout.
      await room.connect(credentials.serverUrl, credentials.participantToken);
      await room.localParticipant?.setMicrophoneEnabled(_micEnabled);

      if (!mounted) return;
      setState(() {
        _consentState = consentSm.effectiveState;
        _consentEpoch = consentSm.effectiveEpoch;
        _statusMessage = 'Connected to room ${credentials.roomName ?? ''}';
      });
    } on Object catch (error) {
      await pendingSub?.cancel();
      await pendingListener?.dispose();
      await pendingObserver?.detach();
      if (pendingRoom != null) {
        await pendingRoom.disconnect();
        await pendingRoom.dispose();
      }
      pendingTokenSource?.clearSecrets();
      await pendingConsentSm?.dispose();
      await _cleanupCall();
      if (!mounted) return;
      setState(() {
        _errorMessage = _formatError(error);
        _statusMessage = null;
      });
    } finally {
      if (mounted) {
        setState(() => _isConnecting = false);
      }
    }
  }

  Future<void> _toggleMicrophone() async {
    final Room? room = activeRoom;
    if (room == null) return;
    final bool next = !_micEnabled;
    await room.localParticipant?.setMicrophoneEnabled(next);
    if (!mounted) return;
    setState(() => _micEnabled = next);
  }

  Future<void> _updateConsent({required bool grant}) async {
    final OneSayTokenSource? source = _tokenSource;
    final OneSayConsentStateMachine? sm = _consentStateMachine;
    if (source == null || sm == null) return;
    setState(() => _errorMessage = null);
    try {
      final VisitorContentConsentResource res = grant
          ? await source.grantVisitorConsent(noticeVersion: 'v1')
          : await source.withdrawVisitorConsent();
      sm.applyResource(res);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = _formatError(error));
    }
  }

  Future<void> _cleanupCall() async {
    await _consentSub?.cancel();
    _consentSub = null;
    await _roomEvents?.dispose();
    _roomEvents = null;
    await _consentObserver?.detach();
    _consentObserver = null;

    final Room? room = activeRoom;
    activeRoom = null;
    if (room != null) {
      await room.disconnect();
      await room.dispose();
    }

    // Zeroize in-memory guest secrets and discard spent token source.
    _tokenSource?.clearSecrets();
    _tokenSource = null;

    await _consentStateMachine?.dispose();
    _consentStateMachine = null;

    if (mounted) {
      setState(() {
        _consentState = VisitorContentConsentState.denied;
        _consentEpoch = 0;
        _statusMessage = null;
      });
    }
  }

  static String _formatError(Object error) {
    if (error is OneSayError) {
      if (error.requestId != null) {
        return '${error.message} [${error.rawCode}, request: ${error.requestId}]';
      }
      return '${error.message} [${error.rawCode}]';
    }
    return error.toString();
  }

  @override
  Widget build(BuildContext context) {
    final bool connected = activeRoom != null;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        TextField(
          controller: widget.customEndpointController,
          enabled: !connected,
          decoration: const InputDecoration(
            labelText: 'Custom Control API URL (optional, defaults to Production)',
            hintText: 'https://api.onesay.com',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _joinSecretController,
          enabled: !connected,
          obscureText: true,
          decoration: const InputDecoration(labelText: 'Guest Join Secret (43 chars)'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _displayNameController,
          enabled: !connected,
          decoration: const InputDecoration(labelText: 'Display Name'),
        ),
        SwitchListTile(
          title: const Text('Allow conversation content delivery'),
          value: _allowContentDelivery,
          onChanged: connected ? null : (bool v) => setState(() => _allowContentDelivery = v),
        ),
        const SizedBox(height: 12),
        if (!connected)
          FilledButton(
            onPressed: _isConnecting ? null : _startCall,
            child: Text(_isConnecting ? 'Connecting...' : 'Start AI Agent Call'),
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('Consent: ${_consentState.wireValue} (epoch $_consentEpoch)'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OutlinedButton(
                    onPressed: _toggleMicrophone,
                    child: Text(_micEnabled ? 'Mute Mic' : 'Unmute Mic'),
                  ),
                  OutlinedButton(
                    onPressed: () => _updateConsent(grant: true),
                    child: const Text('Grant Consent'),
                  ),
                  OutlinedButton(
                    onPressed: () => _updateConsent(grant: false),
                    child: const Text('Withdraw Consent'),
                  ),
                  FilledButton.tonal(
                    onPressed: _cleanupCall,
                    child: const Text('Hang Up'),
                  ),
                ],
              ),
            ],
          ),
        if (_statusMessage != null) ...<Widget>[
          const SizedBox(height: 12),
          Text(_statusMessage!),
        ],
        if (_errorMessage != null) ...<Widget>[
          const SizedBox(height: 12),
          Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
        ],
      ],
    );
  }
}

final class HardwarePairingTab extends StatefulWidget {
  const HardwarePairingTab({
    super.key,
    required this.customEndpointController,
  });

  final TextEditingController customEndpointController;

  @override
  State<HardwarePairingTab> createState() => _HardwarePairingTabState();
}

final class _HardwarePairingTabState extends State<HardwarePairingTab> {
  final TextEditingController _bearerTokenController = TextEditingController();
  final TextEditingController _qrUrlController = TextEditingController();
  final TextEditingController _userCodeController = TextEditingController();

  DevicePairingLookupResource? _lookup;
  DevicePairingClaimResource? _claimed;
  List<MyDeviceSummary> _devices = const <MyDeviceSummary>[];
  bool _busy = false;
  String? _errorMessage;

  @override
  void dispose() {
    _bearerTokenController.dispose();
    _qrUrlController.dispose();
    _userCodeController.dispose();
    super.dispose();
  }

  OneSayControlClient _createClient() {
    final OneSayEnvironment environment = resolveStarterEnvironment(
      widget.customEndpointController.text,
    );
    return OneSayControlClient.withBearerToken(
      environment: environment,
      bearerToken: _bearerTokenController.text.trim(),
    );
  }

  void _parseQr() {
    setState(() => _errorMessage = null);
    try {
      final ParsedPairingQrCode parsed =
          OneSayHardwarePairing.parsePairingQrUrl(_qrUrlController.text);
      _userCodeController.text = parsed.formattedUserCode;
    } on Object catch (error) {
      setState(() => _errorMessage = error.toString());
    }
  }

  Future<void> _lookupHardware() async {
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    final OneSayControlClient client = _createClient();
    try {
      final OneSayResponse<DevicePairingLookupResource> res =
          await client.lookupDevicePairing(_userCodeController.text);
      if (!mounted) return;
      setState(() => _lookup = res.value);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _claimHardware() async {
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    final OneSayControlClient client = _createClient();
    try {
      final OneSayResponse<DevicePairingClaimResource> res = await client.claimDevicePairing(
        DevicePairingConfirmRequest(
          userCode: _userCodeController.text,
          workspaceMode: 'personal_default',
        ),
      );
      if (!mounted) return;
      setState(() => _claimed = res.value);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshMyDevices() async {
    setState(() {
      _busy = true;
      _errorMessage = null;
    });
    final OneSayControlClient client = _createClient();
    try {
      final OneSayResponse<List<MyDeviceSummary>> res = await client.listMyDevices();
      if (!mounted) return;
      setState(() => _devices = res.value);
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _errorMessage = error.toString());
    } finally {
      client.close();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final DevicePairingLookupResource? lookup = _lookup;
    final DevicePairingClaimResource? claimed = _claimed;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        TextField(
          controller: _bearerTokenController,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Short-lived user bearer token (never osp_*)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _qrUrlController,
          decoration: const InputDecoration(labelText: 'Scanned QR URL (/pair?code=...)'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: _parseQr, child: const Text('Extract Code from QR URL')),
        const SizedBox(height: 12),
        TextField(
          controller: _userCodeController,
          decoration: const InputDecoration(labelText: '6-character pairing code (XXX-XXX)'),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: <Widget>[
            FilledButton(
              onPressed: _busy ? null : _lookupHardware,
              child: const Text('Look Up Hardware'),
            ),
            if (lookup != null && lookup.status == 'pending')
              FilledButton.tonal(
                onPressed: _busy ? null : _claimHardware,
                child: const Text('Claim Device'),
              ),
            OutlinedButton(
              onPressed: _busy ? null : _refreshMyDevices,
              child: const Text('Refresh My Devices'),
            ),
          ],
        ),
        if (lookup != null) ...<Widget>[
          const SizedBox(height: 12),
          Text('Pending: ${lookup.model} (${lookup.boardFamily}) • ${lookup.hardwareShortId}'),
        ],
        if (claimed != null) ...<Widget>[
          const SizedBox(height: 12),
          Text('Claimed device: ${claimed.device.id} (${claimed.status})'),
        ],
        if (_devices.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          const Text('My Devices:', style: TextStyle(fontWeight: FontWeight.bold)),
          for (final MyDeviceSummary item in _devices)
            ListTile(
              dense: true,
              title: Text(item.device.name),
              subtitle: Text('${item.device.model} • ${item.device.id}'),
            ),
        ],
        if (_errorMessage != null) ...<Widget>[
          const SizedBox(height: 12),
          Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
        ],
      ],
    );
  }
}
