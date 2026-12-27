part of 'right_sidebar.dart';

class _DetailSections {
  const _DetailSections({
    required this.top,
    this.items = const [],
    this.bottom = const [],
  });

  final List<Widget> top;
  final List<Widget> items;
  final List<Widget> bottom;
}

class _SidebarDetail extends StatefulWidget {
  const _SidebarDetail({
    super.key,
    required this.kind,
    required this.data,
    required this.adapter,
    required this.onSelectAdapter,
    required this.busy,
    required this.send,
    required this.pad,
    this.error,
  });

  final String kind;
  final Map<String, Object?> data;
  final Map? adapter;
  final ValueChanged<String?> onSelectAdapter;
  final bool busy;
  final Future<bool> Function(String action, {Object? value, Object? target})
  send;
  final double pad;
  final Widget? error;

  @override
  State<_SidebarDetail> createState() => _SidebarDetailState();
}

class _SidebarDetailState extends State<_SidebarDetail> {
  String? _expanded;
  bool _scanning = false;

  Future<void> _scanWifi() async {
    setState(() => _scanning = true);
    try {
      await widget.send('sidebar.wifi-scan');
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  void _expand(String id) =>
      setState(() => _expanded = _expanded == id ? null : id);

  /// Opens a Remya Settings page; null while Settings is not installed.
  VoidCallback? _settings(String page) => remyaSettingsInstalled()
      ? () => widget.send('sidebar.settings', target: page)
      : null;

  Widget _button(
    String label,
    VoidCallback? action, {
    bool exclusive = false,
  }) => FilledButton.tonal(
    onPressed: exclusive && widget.busy ? null : action,
    child: Text(label),
  );

  @override
  Widget build(BuildContext context) {
    final sections = switch (widget.kind) {
      'internet' => _wifi(),
      'bluetooth' => _bluetooth(),
      'audio' => _audio(),
      _ => const _DetailSections(top: []),
    };
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 12,
      children: [
        Padding(
          padding: .symmetric(horizontal: widget.pad),
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 8,
            children: sections.top,
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            primary: false,
            padding: .symmetric(horizontal: widget.pad),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 8,
              children: [?widget.error, ...sections.items],
            ),
          ),
        ),
        if (sections.bottom.isNotEmpty)
          Padding(
            padding: .symmetric(horizontal: widget.pad),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 8,
              children: sections.bottom,
            ),
          ),
      ],
    );
  }

  _DetailSections _wifi() {
    final network = _map(widget.data['network']);
    final device = _rowsOf<Map>(network['devices'])
        .where((device) => device['interface'] == network['adapter'])
        .firstOrNull;
    final accessPoints = _rowsOf<Map>(device?['networks'])
      ..sort((a, b) {
        final connected =
            (b['in_use'] == true ? 1 : 0) - (a['in_use'] == true ? 1 : 0);
        return connected == 0
            ? ((b['signal'] as int?) ?? 0).compareTo((a['signal'] as int?) ?? 0)
            : connected;
      });
    final enabled = network['wifi_enabled'] == true;
    final canConnect = enabled && device != null;
    final connecting = network['connecting'];
    final failure = _map(network['failure']);
    final connectedIsVisible = accessPoints.any(
      (point) => point['in_use'] == true,
    );
    final connectedName = device?['connection'];
    if (!connectedIsVisible && connectedName is String) {
      accessPoints.insert(0, {
        'in_use': true,
        'ssid': connectedName,
        'known_uuid': device?['uuid'],
      });
    }
    return _DetailSections(
      top: [
        Row(
          children: [
            Expanded(child: Text(l10n.availableNetworks)),
            BarRefreshButton(
              tooltip: l10n.scanForWiFiNetworks,
              busy: _scanning,
              onPressed: canConnect ? _scanWifi : null,
            ),
          ],
        ),
      ],
      items: [
        if (network['available'] != true || device == null)
          Text(l10n.wiFiUnavailable)
        else if (!enabled)
          Text(l10n.wiFiIsOff)
        else if (accessPoints.isEmpty)
          Text(l10n.noNetworksFound),
        if (failure['ssid'] case final String ssid) ...[
          Text(
            failure['message'] as String? ?? l10n.couldNotConnectTo(ssid: ssid),
          ),
          if (failure['needs_password'] == true)
            Align(
              alignment: .centerLeft,
              child: _button(
                l10n.enterPassword,
                () => _wifiCredentials(
                  ssid: ssid,
                  uuid: failure['uuid'] as String?,
                  hidden:
                      failure['uuid'] == null &&
                      !accessPoints.any((point) => point['ssid'] == ssid),
                ),
                exclusive: true,
              ),
            ),
        ],
        if (enabled)
          for (final point in accessPoints) _wifiRow(point, device, connecting),
      ],
      bottom: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (_settings('wifi') case final open?)
              _button(l10n.networkSettings, open),
            _button(
              l10n.hiddenNetwork,
              canConnect && connecting == null
                  ? () => _wifiCredentials()
                  : null,
              exclusive: true,
            ),
          ],
        ),
      ],
    );
  }

  Widget _wifiRow(Map point, Map? device, Object? connecting) {
    final ssid = point['ssid'] as String;
    final uuid = point['known_uuid'] as String?;
    final selected = point['in_use'] == true;
    final security = point['security'];
    final secured = security != null && security != 'open';
    final signal = point['signal'] as int?;
    final frequency = point['frequency'] as num?;
    final expanded = _expanded == ssid;
    final pending = connecting == ssid;
    final supported =
        uuid != null ||
        const {'open', 'wpa', 'wpa2', 'wpa3'}.contains(security);
    final subtitle = [
      if (pending)
        l10n.connecting
      else if (selected)
        l10n.connected
      else if (uuid != null)
        l10n.savedNetwork,
      if (selected && frequency != null)
        '${frequency >= 5900
            ? 6
            : frequency >= 4900
            ? 5
            : 2.4} GHz',
      if (device?['speed_mbps'] case final num speed when selected)
        '$speed Mb/s',
      if (!pending && !selected) secured ? l10n.secured : l10n.openNetwork,
    ].join(' • ');
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        _DetailRow(
          icon: switch (signal) {
            final int value when value < 30 => Icons.network_wifi_1_bar_rounded,
            final int value when value < 55 => Icons.network_wifi_2_bar_rounded,
            final int value when value < 75 => Icons.network_wifi_3_bar_rounded,
            _ => Icons.wifi_rounded,
          },
          title: ssid,
          subtitle: subtitle,
          selected: selected,
          pending: pending,
          trailing: secured ? Icons.lock_rounded : null,
          onTap: selected
              ? () => _expand(ssid)
              : widget.busy || connecting != null
              ? null
              : !supported
              ? _settings('wifi')
              : secured && uuid == null
              ? () => _wifiCredentials(ssid: ssid)
              : () => widget.send(
                  'sidebar.wifi-connect',
                  value: uuid == null ? {'ssid': ssid} : {'uuid': uuid},
                ),
        ),
        if (selected && expanded)
          Wrap(
            spacing: 4,
            children: [
              TextButton(
                onPressed: () => widget.send('sidebar.wifi-disconnect'),
                child: Text(l10n.disconnect),
              ),
              if (uuid != null)
                TextButton(
                  onPressed: widget.busy
                      ? null
                      : () async {
                          if (await _confirm(
                                l10n.forgetName(name: ssid),
                                l10n.forget,
                              ) &&
                              mounted) {
                            await widget.send(
                              'sidebar.wifi-forget',
                              target: uuid,
                            );
                          }
                        },
                  child: Text(l10n.forget),
                ),
              TextButton(
                onPressed: () => _wifiDetails(point, device),
                child: Text(l10n.details),
              ),
            ],
          ),
      ],
    );
  }

  Future<void> _wifiDetails(Map point, Map? device) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(point['ssid'] as String),
      content: Column(
        mainAxisSize: .min,
        crossAxisAlignment: .start,
        spacing: 8,
        children: [
          if (point['security'] case final String security)
            Text(l10n.securityOf(security: security.toUpperCase())),
          if (point['signal'] case final int signal)
            PercentText(
              '$signal',
              message: (percent) => l10n.signalStrength(percent: percent),
            ),
          if (point['frequency'] case final int frequency)
            Text(l10n.frequencyMhz(frequency: frequency)),
          if (device?['speed_mbps'] case final int speed)
            Text(l10n.linkSpeedMbS(speed: speed)),
          for (final address in _rowsOf<String>(device?['ipv4']))
            Text('IPv4: $address'),
          for (final address in _rowsOf<String>(device?['ipv6']))
            Text('IPv6: $address'),
          if (device?['gateway'] case final String gateway)
            Text(l10n.gateway(gateway: gateway)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.done),
        ),
      ],
    ),
  );

  Future<void> _wifiCredentials({
    String? ssid,
    String? uuid,
    bool? hidden,
  }) async {
    final request = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (context) => _WifiCredentials(
        ssid: ssid,
        uuid: uuid,
        hidden: hidden ?? ssid == null,
      ),
    );
    if (mounted && request != null) {
      await widget.send('sidebar.wifi-connect', value: request);
    }
  }

  Future<bool> _confirm(String title, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  _DetailSections _bluetooth() {
    final bluetooth = _map(widget.data['bluetooth']);
    final adapter = widget.adapter;
    final adapters = _rowsOf<Map>(bluetooth['adapters']);
    final adapterId = adapter?['id'];
    final enabled = adapter?['powered'] == true;
    final scanning = _rowsOf<String>(bluetooth['scanning']).contains(adapterId);
    final pairing = bluetooth['operation'] != null;
    final prompt = _map(bluetooth['prompt']);
    final devices =
        _rowsOf<Map>(bluetooth['devices'])
            .where(
              (device) =>
                  device['adapter'] == adapterId &&
                  device['blocked'] != true &&
                  (scanning ||
                      device['paired'] == true ||
                      device['bonded'] == true ||
                      device['connected'] == true),
            )
            .toList()
          ..sort(
            (a, b) =>
                (b['connected'] == true ? 1 : 0) -
                (a['connected'] == true ? 1 : 0),
          );
    return _DetailSections(
      top: [
        Text(
          adapterId == null
              ? l10n.bluetoothUnavailable
              : enabled
              ? l10n.bluetoothDevices
              : l10n.bluetoothIsOff,
        ),
        if (adapters.length > 1)
          DropdownButton<String>(
            isExpanded: true,
            value: adapterId as String?,
            onChanged: pairing ? null : widget.onSelectAdapter,
            items: [
              for (final item in adapters)
                DropdownMenuItem(
                  value: item['id'] as String,
                  child: Text(
                    item['name'] as String? ?? item['address'] as String,
                  ),
                ),
            ],
          ),
      ],
      items: [
        if (bluetooth['error'] case final String error) Text(error),
        if (prompt.isNotEmpty)
          _PairPrompt(
            key: ValueKey(prompt['id']),
            prompt: prompt,
            busy: widget.busy,
            send: (value) =>
                widget.send('sidebar.bluetooth-respond', value: value),
          ),
        if (pairing)
          Align(
            alignment: .centerLeft,
            child: _button(
              l10n.cancelPairing,
              () => widget.send(
                'sidebar.bluetooth-cancel',
                value: <String, Object?>{},
              ),
              exclusive: true,
            ),
          ),
        for (final device in devices) ...[
          _DetailRow(
            icon: Icons.bluetooth_rounded,
            title: device['name'] as String? ?? device['address'] as String,
            subtitle: device['connected'] == true
                ? l10n.connected
                : device['paired'] == true || device['bonded'] == true
                ? l10n.paired
                : l10n.available,
            selected: device['connected'] == true,
            trailing: Icons.chevron_right_rounded,
            onTap: () => _expand(device['id'] as String),
          ),
          if (_expanded == device['id'])
            Wrap(
              spacing: 8,
              children: [
                _button(
                  device['connected'] == true
                      ? l10n.disconnect
                      : device['paired'] == true
                      ? l10n.connect
                      : l10n.pair,
                  enabled && !pairing
                      ? () => _deviceAction(
                          device['connected'] == true
                              ? 'disconnect'
                              : device['paired'] == true
                              ? 'connect'
                              : 'pair',
                          device,
                        )
                      : null,
                  exclusive:
                      device['connected'] != true && device['paired'] != true,
                ),
                if (device['paired'] == true || device['bonded'] == true)
                  _button(
                    l10n.forget,
                    !pairing && enabled
                        ? () async {
                            if (await _confirm(
                                  l10n.forgetName(
                                    name:
                                        '${device['name'] ?? device['address']}',
                                  ),
                                  l10n.forget,
                                ) &&
                                mounted) {
                              await _deviceAction('forget', device);
                            }
                          }
                        : null,
                    exclusive: true,
                  ),
              ],
            ),
        ],
      ],
      bottom: [
        Wrap(
          spacing: 8,
          children: [
            if (_settings('bluetooth') case final open?)
              _button(l10n.bluetoothSettings, open),
            _button(
              scanning ? l10n.stopScan : l10n.scan,
              enabled && !pairing
                  ? () => widget.send(
                      'sidebar.bluetooth-scan',
                      value: {'adapter': adapterId, 'enabled': !scanning},
                    )
                  : null,
            ),
          ],
        ),
      ],
    );
  }

  Future<bool> _deviceAction(String action, Map device) => widget.send(
    'sidebar.bluetooth-$action',
    value: {'adapter': device['adapter'], 'device': device['id']},
  );

  _DetailSections _audio() {
    final system = _map(_map(widget.data['sound'])['system']);
    final devices = _rowsOf<Map>(system['devices'])
        .where((device) => device['direction'] == 'output')
        .toList();
    return _DetailSections(
      top: [
        Text(
          devices.isEmpty ? l10n.audioOutputUnavailable : l10n.outputDevices,
        ),
      ],
      items: [
        for (final device in devices)
          _DetailRow(
            icon: soundDeviceIcon(device['kind']),
            title: device['description'] as String? ?? device['name'] as String,
            subtitle: device['name'] == system['default_output']
                ? l10n.defaultOutput
                : l10n.available,
            selected: device['name'] == system['default_output'],
            onTap: device['name'] == system['default_output']
                ? null
                : () => widget.send(
                    'sidebar.output-device',
                    target: device['name'],
                  ),
          ),
      ],
      bottom: [
        if (_settings('sound-volume') case final open?)
          Align(
            alignment: .centerLeft,
            child: _button(l10n.soundSettings, open),
          ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.selected = false,
    this.pending = false,
    this.trailing,
    this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final bool pending;
  final IconData? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: selected ? colors.primaryContainer : Colors.transparent,
      borderRadius: .circular(selected ? 24 : 20),
      clipBehavior: .antiAlias,
      child: InkWell(
        onTap: onTap,
        hoverColor: selected || pending
            ? Colors.transparent
            : colors.onSurface.withValues(alpha: .08),
        child: Padding(
          padding: const .fromLTRB(8, 8, 16, 8),
          child: Row(
            spacing: 12,
            children: [
              Material(
                color: selected
                    ? colors.primary
                    : colors.surfaceContainerHighest,
                borderRadius: .circular(selected ? 14 : 22),
                child: SizedBox.square(
                  dimension: 44,
                  child: Icon(
                    icon,
                    size: 20,
                    color: selected
                        ? colors.onPrimary
                        : colors.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: _SidebarLabel(
                  title,
                  subtitle,
                  titleColor: selected ? colors.onPrimaryContainer : null,
                  subtitleColor: pending
                      ? colors.primary
                      : selected
                      ? colors.onPrimaryContainer
                      : null,
                ),
              ),
              if (pending)
                const SizedBox.square(dimension: 18, child: LoadingIndicator())
              else if ((selected ? Icons.check_rounded : trailing)
                  case final mark?)
                Icon(
                  mark,
                  size: 18,
                  color: selected
                      ? colors.onPrimaryContainer
                      : colors.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WifiCredentials extends StatefulWidget {
  const _WifiCredentials({this.ssid, this.uuid, required this.hidden});
  final String? ssid;
  final String? uuid;
  final bool hidden;

  @override
  State<_WifiCredentials> createState() => _WifiCredentialsState();
}

class _WifiCredentialsState extends State<_WifiCredentials> {
  late final _name = TextEditingController(
    text: widget.hidden ? widget.ssid : null,
  );
  final _password = TextEditingController();
  String _security = 'wpa2';
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  void _connect() {
    final name = widget.hidden ? _name.text : widget.ssid!;
    final password = _security == 'open' ? null : _password.text;
    if (name.isEmpty || (password != null && password.length < 8)) {
      setState(() => _error = l10n.enterTheNetworkNameAndAValid);
      return;
    }
    Navigator.pop(context, {
      if (widget.uuid case final uuid?) 'uuid': uuid else 'ssid': name,
      'password': ?password,
      if (widget.hidden) 'hidden_security': _security,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(widget.hidden ? l10n.hiddenNetwork2 : widget.ssid!),
    content: Column(
      mainAxisSize: .min,
      spacing: 12,
      children: [
        if (widget.hidden) ...[
          TextField(
            controller: _name,
            autofocus: true,
            decoration: InputDecoration(labelText: l10n.networkName),
          ),
          DropdownButtonFormField<String>(
            initialValue: _security,
            decoration: InputDecoration(labelText: l10n.security),
            items: [
              DropdownMenuItem(value: 'wpa2', child: Text(l10n.wpa2Personal)),
              DropdownMenuItem(value: 'wpa3', child: Text(l10n.wpa3Personal)),
              DropdownMenuItem(value: 'open', child: Text(l10n.open)),
            ],
            onChanged: (value) => setState(() => _security = value!),
          ),
        ],
        if (_security != 'open')
          TextField(
            controller: _password,
            autofocus: !widget.hidden,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            decoration: InputDecoration(labelText: l10n.password),
            onSubmitted: (_) => _connect(),
          ),
        if (_error case final error?) Text(error),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(l10n.cancel),
      ),
      FilledButton(onPressed: _connect, child: Text(l10n.connect)),
    ],
  );
}

class _PairPrompt extends StatefulWidget {
  const _PairPrompt({
    super.key,
    required this.prompt,
    required this.busy,
    required this.send,
  });
  final Map prompt;
  final bool busy;
  final ValueChanged<Map<String, Object?>> send;

  @override
  State<_PairPrompt> createState() => _PairPromptState();
}

class _PairPromptState extends State<_PairPrompt> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.prompt['kind'] as String? ?? '';
    final pin = kind == 'RequestPinCode';
    final passkey = kind == 'RequestPasskey';
    final display = kind.startsWith('Display');
    final valid = pin
        ? RegExp(r'^[a-zA-Z0-9]{1,16}$').hasMatch(_code.text)
        : !passkey || RegExp(r'^\d{1,6}$').hasMatch(_code.text);
    return Column(
      crossAxisAlignment: .start,
      spacing: 8,
      children: [
        Text(
          pin || passkey
              ? l10n.enterThePairingCode
              : display
              ? l10n.enterThisCodeOnYourDevice
              : l10n.confirmBluetoothPairing,
        ),
        if (widget.prompt['code'] case final String code)
          Text(code, style: Theme.of(context).textTheme.titleLarge),
        if (pin || passkey)
          TextField(
            controller: _code,
            decoration: InputDecoration(labelText: l10n.pairingCode),
            onChanged: (_) => setState(() {}),
          ),
        if (!display)
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed: widget.busy || !valid
                    ? null
                    : () => widget.send({
                        'request': widget.prompt['id'],
                        'accept': true,
                        if (pin) 'pin': _code.text,
                        if (passkey) 'passkey': int.parse(_code.text),
                      }),
                child: Text(l10n.confirm2),
              ),
              TextButton(
                onPressed: widget.busy
                    ? null
                    : () => widget.send({
                        'request': widget.prompt['id'],
                        'accept': false,
                      }),
                child: Text(l10n.reject),
              ),
            ],
          ),
      ],
    );
  }
}
