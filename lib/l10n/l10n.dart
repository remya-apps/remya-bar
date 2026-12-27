import 'package:remya_ui/remya_ui.dart';

import 'generated/app_localizations.dart';

final _messages = RemyaMessages(lookupAppLocalizations);

/// The messages of this app in the current interface language.
AppLocalizations get l10n => _messages.current;
