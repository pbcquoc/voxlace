import 'dart:convert';
import 'dart:ui' show Locale, PlatformDispatcher, TextDirection;

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' hide TextDirection;

/// App UI languages: `assets/l10n/<code>.json`. English is the source and the fallback for any missing key.
/// Codes are iOS language IDs (also the `.lproj` folder names).
const uiLanguages = <String>[
  'en', 'vi', 'ru', 'uk', 'es', 'it', 'pt', 'fr', 'de', 'zh-Hans', 'zh-Hant', 'ja', 'ko', 'th', 'lo', 'km', 'my', //
  'id', 'ms', 'hi', 'mr', 'ur', 'bn', 'gu', 'pa', 'si', 'or', 'as', 'ta', 'te', 'kn', 'ml', 'ar', 'fa', 'he', //
  'tr', 'az', 'ku', 'ckb', 'am', 'pl', 'cs', 'sk', 'bg', 'sr', 'sr-Latn', 'hr', 'bs', 'sl', 'mk', 'be', 'ro', //
  'sq', 'el', 'hu', 'fi', 'et', 'lt', 'lv', 'nl', 'sv', 'nb', 'da', 'is', 'af', 'ka', 'hy', 'kk', 'ky', 'uz', //
  'tg', 'tk', 'mn', 'tt', 'ba',
];

const _rtl = {'ar', 'fa', 'he', 'ur', 'ckb'};

/// Material (system texts) has no translations for these; it falls back to English there.
const _noMaterial = {'ku', 'ckb', 'tg', 'tk', 'tt', 'ba'};

/// Our code for an iOS/Flutter locale, or null when the app has no such UI language.
String? uiLanguageFor(Locale l) {
  final lang = l.languageCode, script = l.scriptCode, region = l.countryCode;
  switch (lang) {
    case 'zh':
      final hant = script == 'Hant' || (script == null && const {'TW', 'HK', 'MO'}.contains(region));
      return hant ? 'zh-Hant' : 'zh-Hans';
    case 'yue':
      return 'zh-Hant';
    case 'sr':
      return script == 'Latn' ? 'sr-Latn' : 'sr';
    case 'no' || 'nn' || 'nb':
      return 'nb';
    case 'fil':
      return null;
  }
  return uiLanguages.contains(lang) ? lang : null;
}

/// UI strings in the device language (or `--dart-define=APP_LANG=<code>`), English for anything missing.
class L {
  L(this.code, [this._tr = const {}, this._en = const {}]);
  final String code;
  final Map<String, dynamic> _tr;
  final Map<String, dynamic> _en;

  bool get vi => code == 'vi';
  bool get rtl => _rtl.contains(code);
  TextDirection get direction => rtl ? TextDirection.rtl : TextDirection.ltr;

  /// For intl dates/numbers/plurals.
  String get _intl => switch (code) {
    'zh-Hans' => 'zh_CN',
    'zh-Hant' => 'zh_TW',
    'sr-Latn' => 'sr_Latn',
    final c => c,
  };

  String get _date => DateFormat.localeExists(_intl) ? _intl : (DateFormat.localeExists(code) ? code : 'en');

  /// The locale handed to MaterialApp (system texts: text selection menu, date pickers).
  Locale get materialLocale => switch (code) {
    'zh-Hans' => const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    'zh-Hant' => const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'),
    'sr-Latn' => const Locale.fromSubtags(languageCode: 'sr', scriptCode: 'Latn'),
    final c when _noMaterial.contains(c) => const Locale('en'),
    final c => Locale(c),
  };

  /// "1.5" -> "1,5" where the language writes a decimal comma.
  String decimal(String s) => _comma ? s.replaceAll('.', ',') : s;
  bool get _comma {
    try {
      return NumberFormat.decimalPattern(_intl).symbols.DECIMAL_SEP == ',';
    } catch (_) {
      return false;
    }
  }

  static L current = L('en');

  /// `--dart-define=APP_LANG=<code>` forces a language (store screenshots, tests).
  static const _forced = String.fromEnvironment('APP_LANG');

  /// The first preferred device language the app has, else English.
  static String deviceLanguage() {
    if (_forced.isNotEmpty) return _forced;
    for (final l in PlatformDispatcher.instance.locales) {
      final c = uiLanguageFor(l);
      if (c != null) return c;
    }
    return 'en';
  }

  static Future<Map<String, dynamic>> _read(String code) async =>
      (jsonDecode(await rootBundle.loadString('assets/l10n/$code.json')) as Map<String, dynamic>);

  /// Loads the table for [code] (device language by default). Call before the first frame.
  static Future<void> load([String? code]) async {
    code ??= deviceLanguage();
    if (!uiLanguages.contains(code)) code = 'en';
    final en = await _read('en');
    var tr = en;
    if (code != 'en') {
      try {
        tr = await _read(code);
      } catch (_) {
        code = 'en'; // a missing table must never block the app
      }
    }
    await initializeDateFormatting();
    current = L(code, tr, en);
  }

  Object? _raw(String key) => (_tr['strings'] as Map?)?[key] ?? (_en['strings'] as Map?)?[key];

  String _fill(String s, Map<String, Object> args) {
    for (final e in args.entries) {
      s = s.replaceAll('{${e.key}}', '${e.value}');
    }
    return s;
  }

  String _(String key, [Map<String, Object> args = const {}]) {
    final v = _raw(key);
    return _fill(v is String ? v : key, args);
  }

  /// Plural forms: {"zero","one","two","few","many","other"} (CLDR), "other" is required.
  String _n(String key, int n) {
    final v = _raw(key);
    if (v is! Map) return '$n';
    String? f(String c) => v[c] as String?;
    final other = f('other') ?? '{n}';
    String s;
    try {
      s = Intl.pluralLogic(
        n,
        locale: _intl,
        zero: f('zero'),
        one: f('one'),
        two: f('two'),
        few: f('few'),
        many: f('many'),
        other: other,
      );
    } catch (_) {
      s = n == 1 ? (f('one') ?? other) : other;
    }
    return _fill(s, {'n': n});
  }

  /// A transcription language's name in the UI language.
  String langName(String code, {required String en, required String vi}) => switch (this.code) {
    'vi' => vi,
    'en' => en,
    _ => ((_tr['langs'] as Map?)?[code] as String?) ?? en,
  };

  String get appName => 'Voxlace';

  // Common
  String get cancel => _('cancel');
  String get save => _('save');
  String get ok => 'OK';
  String get done => _('done');
  String get delete => _('delete');
  String get rename => _('rename');
  String get close => _('close');
  String get retry => _('retry');
  String get nameHint => _('nameHint');
  String get somethingWrong => _('somethingWrong');

  // Home
  String get searchAll => _('searchAll');
  String get record => _('record');
  String get importFile => _('importFile');
  String get libraryTitle => _('libraryTitle');
  String get emptyTitle => _('emptyTitle');
  String get emptyBody => _('emptyBody');
  String get offlineNote => _('offlineNote');
  String get sampleBadge => _('sampleBadge');
  String get sampleTitleVi => _('sampleTitleVi');
  String get sampleTitleEn => _('sampleTitleEn');
  String recordingTitle(DateTime d) => _('recordingTitle', {'date': _dayMonth(d), 'time': _hm(d)});
  String _dayMonth(DateTime d) => switch (code) {
    'vi' => '${d.day}/${d.month}',
    'en' => '${_mon(d.month)} ${d.day}',
    _ => DateFormat.MMMd(_date).format(d),
  };
  String _hm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  String _mon(int m) =>
      const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][m - 1];
  String dateShort(DateTime d) => switch (code) {
    'vi' => '${d.day}/${d.month}/${d.year}',
    'en' => '${_mon(d.month)} ${d.day}, ${d.year}',
    _ => DateFormat.yMMMd(_date).format(d),
  };
  String get stNone => _('stNone');
  String stRunning(int pct) => _('stRunning', {'pct': pct});
  String get stQueued => _('stQueued');
  String stPaused(int pct) => _('stPaused', {'pct': pct});
  String get stDone => _('stDone');
  String get stFailed => _('stFailed');
  String get interruptedBadge => _('interruptedBadge');
  String get recoveredBadge => _('recoveredBadge');
  String noResults(String q) => _('noResults', {'q': q});
  String hits(int n) => _n('hits', n);
  String listenFrom(String at) => _('listenFrom', {'at': at});
  String get searchTip => _('searchTip');
  String get importing => _('importing');
  String imported(int n) => _n('imported', n);
  String get importFailed => _('importFailed');
  String get deleteRecTitle => _('deleteRecTitle');
  String get deleteRecBody => _('deleteRecBody');

  // Record
  String get recordingNow => _('recordingNow');
  String get pausedNow => _('pausedNow');
  String get pause => _('pause');
  String get resume => _('resume');
  String get addMarker => _('addMarker');
  String get stopSave => _('stopSave');
  String get saving => _('saving');
  String markerN(int n) => _('markerN', {'n': n});
  String get lockNote => _('lockNote');
  String get interruptedTitle => _('interruptedTitle');
  String get interruptedBody => _('interruptedBody');
  String get micDenied => _('micDenied');
  String get openSettings => _('openSettings');
  String get leaveRecording => _('leaveRecording');
  String get leaveRecordingBody => _('leaveRecordingBody');

  // Recording detail
  String get transcribe => _('transcribe');
  String get chooseLang => _('chooseLang');
  String get langVi => _('langVi');
  String get langEn => _('langEn');
  String get langAuto => _('langAuto');
  String get langAutoNote => _('langAutoNote');
  String get checkingLang => _('checkingLang');

  /// "Tiếng Hàn" -> "tiếng Hàn" inside a Vietnamese sentence.
  /// Other languages that lowercase names mid-sentence set `"langMidLower": true` in their table.
  String _mid(String lang) {
    if (vi) return lang.startsWith('Tiếng ') ? 't${lang.substring(1)}' : lang;
    if (_tr['langMidLower'] == true && lang.isNotEmpty) return lang[0].toLowerCase() + lang.substring(1);
    return lang;
  }

  String soundsLike(String lang) => _('soundsLike', {'lang': _mid(lang)});
  String soundsLikeBody(String lang, String size) => _('soundsLikeBody', {'lang': _mid(lang), 'size': size});
  String get listeningLang => _('listeningLang');
  String heardLang(String lang) => _('heardLang', {'lang': _mid(lang)});
  String get addLangs => _('addLangs');
  String get addLangsNote => _('addLangsNote');
  String get keepDetect => _('keepDetect');
  String downloadLangShort(String lang) => _('downloadLangShort', {'lang': _mid(lang)});
  String get moreLangs => _('moreLangs');
  String get pickLang => _('pickLang');
  String get searchLang => _('searchLang');
  String get langBuiltIn => _('langBuiltIn');
  String get langDownloaded => _('langDownloaded');
  String get langBeta => _('langBeta');
  String get langBetaNote => _('langBetaNote');
  String get langNotFound => _('langNotFound');
  String langPackNote(String size) => _('langPackNote', {'size': size});
  String downloadLang(String size) => _('downloadLang', {'size': size});
  String downloadingLang(int pct) => _('downloadingLang', {'pct': pct});
  String get downloadFailed => _('downloadFailed');
  String get langsDownloaded => _('langsDownloaded');
  String get noneDownloaded => _('noneDownloaded');
  String get noLangsDownloaded => _('noLangsDownloaded');
  String langsInPack(String names) => _('langsInPack', {'names': names});
  String deleteLangTitle(String name) => _('deleteLangTitle', {'name': name});
  String get deleteLangBody => _('deleteLangBody');
  String get startTranscribe => _('startTranscribe');
  String estimate(String m) => _('estimate', {'time': m});
  String minutes(int n) => _n('minutes', n);
  String get lessThanMinute => _('lessThanMinute');
  String get txOfflineNote => _('txOfflineNote');
  String get loadingModel => _('loadingModel');
  String transcribing(int pct) => _('transcribing', {'pct': pct});
  String etaLeft(String m) => _('etaLeft', {'time': m});
  String get keepOpen => _('keepOpen');
  String get stop => _('stop');
  String savedUntil(String at, String total) => _('savedUntil', {'at': at, 'total': total});
  String get continueTx => _('continueTx');
  String get discardTx => _('discardTx');
  String get waiting => _('waiting');
  String get txFailed => _('txFailed');
  String get modelMissing => _('modelMissing');
  String get noSpeech => _('noSpeech');
  String get searchInRec => _('searchInRec');
  String matchOf(int i, int n) => _('matchOf', {'i': i, 'n': n});
  String get noMatch => _('noMatch');
  String get editText => _('editText');
  String get setSpeaker => _('setSpeaker');
  String get star => _('star');
  String get unstar => _('unstar');
  String get selectFromHere => _('selectFromHere');
  String get playFromHere => _('playFromHere');
  String get copyText => _('copyText');
  String get copied => _('copied');
  String speakerN(String key) => _('speakerN', {'key': key});
  String get noSpeaker => _('noSpeaker');
  String get newSpeaker => _('newSpeaker');
  String get renameSpeaker => _('renameSpeaker');
  String get applyToFollowing => _('applyToFollowing');
  String get edited => _('edited');
  String get lowConfidence => _('lowConfidence');
  String get followPlayback => _('followPlayback');
  String markersTitle(int n) => _n('markersTitle', n);
  String get rangeHint => _('rangeHint');
  String rangeLabel(String a, String b, int n) => _('rangeLabel', {'a': a, 'b': b, 'lines': _n('lines', n)});
  String get exportRange => _('exportRange');
  String get speed => _('speed');
  String get back10 => _('back10');
  String get fwd10 => _('fwd10');
  String get play => _('play');
  String get pausePlay => _('pausePlay');
  String get interruptedNote => _('interruptedNote');
  String get recoveredNote => _('recoveredNote');
  String get dismiss => _('dismiss');
  String get info => _('info');
  String get infoFormat => _('infoFormat');
  String get infoDuration => _('infoDuration');
  String get infoSize => _('infoSize');
  String get infoOrig => _('infoOrig');
  String get infoCreated => _('infoCreated');
  String get infoLang => _('infoLang');
  String get keptOriginal => _('keptOriginal');
  String get retranscribe => _('retranscribe');
  String get retranscribeBody => _('retranscribeBody');

  // Export
  String get export => _('export');
  String get exportTitle => _('exportTitle');
  String get exportTxt => _('exportTxt');
  String get exportTxtNote => _('exportTxtNote');
  String get exportSrt => _('exportSrt');
  String get exportSrtNote => _('exportSrtNote');
  String get exportClip => _('exportClip');
  String get exportClipNote => _('exportClipNote');
  String get exportAudio => _('exportAudio');
  String get exportAudioNote => _('exportAudioNote');
  String get preparing => _('preparing');
  String get needTranscript => _('needTranscript');

  // Settings
  String get settings => _('settings');
  String get modelSection => _('modelSection');
  String get modelName => _('modelName');
  String get modelInfo => _('modelInfo');
  String get modelLangs => _('modelLangs');
  String get backupSection => _('backupSection');
  String get backup => _('backup');
  String get backupNote => _('backupNote');
  String get restoreBackup => _('restoreBackup');
  String get restoreBackupNote => _('restoreBackupNote');
  String get backupSaved => _('backupSaved');
  String restored(int n) => _n('restored', n);
  String get notBackup => _('notBackup');
  String get restoreSamples => _('restoreSamples');
  String get purchaseSection => _('purchaseSection');
  String get restorePurchases => _('restorePurchases');
  String get proActive => _('proActive');
  String get aboutSection => _('aboutSection');
  String get privacy => _('privacy');
  String get support => _('support');
  // Paywall
  String get proTitle => 'Voxlace Pro';
  String get proSubtitle => _('proSubtitle');
  List<String> get proBenefits => [_('proBenefit1'), _('proBenefit2'), _('proBenefit3')];
  String get unlockPro => _('unlockPro');
  String unlockFor(String p) => _('unlockFor', {'price': p});
  String get restore => _('restore');
  String get purchaseNote => _('purchaseNote');
  String get storeUnavailable => _('storeUnavailable');
  String get freeTxUsed => _('freeTxUsed');
  String get freeExportLocked => _('freeExportLocked');
  String get freeTrialNote => _('freeTrialNote');
}

L get t => L.current;
