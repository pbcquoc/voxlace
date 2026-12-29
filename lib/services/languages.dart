// Generated from the tinyasr mirror's MANIFEST.txt (github.com/pbcquoc/tinyasr-models, release v1-8bdecc4).
// Codes are tinyasr's own (passed to the engine as they are). "beta": under 85% of words right on FLEURS
// (store/benchmark.md).

/// One downloadable model file; it can hold several languages.
class Pack {
  const Pack(this.id, this.gzBytes, this.sha256);
  final String id;

  /// Download size (gzip) and its SHA-256, checked before the file is used.
  final int gzBytes;
  final String sha256;
}

class Lang {
  const Lang(this.code, this.pack, this.en, this.vi, this.native, {this.beta = false});
  final String code;
  final String pack;
  final String en;
  final String vi;
  final String native;
  final bool beta;
}

/// Bundled with the app (ios/Runner/Models/tinyasr, tool/fetch_engine.sh): no download.
const bundledPacks = {'vi', 'en-ru-uk'};

const packs = <String, Pack>{
  'am': Pack('am', 36730123, '51a75b6df8bdc1b1d220015c5a9849499dfe63b8e1c59b7e9d4fa5777f6bb827'),
  'ar': Pack('ar', 31288207, '5fe1ead077de58c3ad899b9ca8f25bf64797872ca8f8a380d41a8ed927e8cbb4'),
  'be': Pack('be', 36771925, '550c75a2e67f7d9a8f9a294a30d174ea3d4e6823035ce7905581f034c406f744'),
  'bg-sr-hr-bs-sl-mk': Pack(
    'bg-sr-hr-bs-sl-mk',
    36792926,
    '633afa5ce0d5f8395bf340c40d74135e8c688e9039d7a29b2f3793ceb1fe55a9',
  ),
  'bn': Pack('bn', 35834382, 'acf676cdf33b97072f83224a5af7af105f1a4d86d7e448b6a4afc5d387cba791'),
  'el': Pack('el', 35845004, 'd3f8672c1908d2bcc34c92ee33b32ea89deea0c0e94559b923d5b4a7f3cc2361'),
  'en-es-it-pt': Pack('en-es-it-pt', 32201841, '7f2dcfcf16abd076769291aff538afa48ae08697c1ec69b90c7b9896f28b2e20'),
  'en-km': Pack('en-km', 30127841, '3c967ecf85208ef859f8610084df306b844f01a82f072aeda1413f960774d590'),
  'en-ru-uk': Pack('en-ru-uk', 33400935, '5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53'),
  'fa': Pack('fa', 35815700, 'aaec798b1752cac92070a21f76ade1eb5773d118990345006f92891978a81514'),
  'fr-de': Pack('fr-de', 32274593, 'bad824503ae2250abab9004e36e863746e540209e01200a2294314e185a6b226'),
  'gu-bn-pa-si-or-as': Pack(
    'gu-bn-pa-si-or-as',
    38290793,
    '5199fb8981ed019731d7baa1b078043607814b9c10ee76f0ef741a4583d9c83d',
  ),
  'he': Pack('he', 37799563, 'dcda824d137c690816796803af6dfccaab82beb3a1d9387e446803b12aa2d365'),
  'hi-mr-ur': Pack('hi-mr-ur', 31845599, '5f537351717b1770462a9d5b5c073e02a8f861b7610afcf517f7b7127cff3840'),
  'hu-fi-et': Pack('hu-fi-et', 37774766, '1a9748a89206e1dd0d34111d36e9c26e6ce81118da9258287601adcaaebca353'),
  'id-ms': Pack('id-ms', 31307751, '6182c427226c7ac59e92690fb86cde8414eba8ecb41af1d048bfb19d0e552756'),
  'ja': Pack('ja', 38764152, 'a45ae9ceefd835f445129186d305162ee40a2c7603b2c8bd762e4a51cbb303d7'),
  'ka-hy': Pack('ka-hy', 36813389, '28977ea8f4dae34968e1bc8f717dc8c34773fdbad97e5991c4fa369e22e5d73b'),
  'kk-ky': Pack('kk-ky', 37766871, '8cebf29c2f128fbbeed46a93681f47303dc80d0418a723671ba56fe2c2da1f06'),
  'ko': Pack('ko', 37771646, '90628502ceb88b0d06f7d47a0d01f2a2c5be7ff5df940050c8a58837396a24f0'),
  'ku': Pack('ku', 36787172, '9036cad19914bbdef6e57e75632c397bfea8a38fa2c247ac07098deb73e4b04a'),
  'lt-lv': Pack('lt-lv', 36807639, '908d833e27a77289c20ff114b9567e45836d33eb7b79af037df649906b7d6991'),
  'mn': Pack('mn', 36715471, '4ad0c074a4996f2e7de27a96504b5967fb53dc218b1c701c7c7b34d87f50f295'),
  'my': Pack('my', 35838550, 'd0deec7b8c745e5f66424c3b98e745d300b0c5f881372a040216dfcbdffda7ce'),
  'nl-sv-no-da-is-af': Pack(
    'nl-sv-no-da-is-af',
    38278216,
    'f3953e13b986071c11fc333ae6d9ca973fc0a67e9364fb5203e4ac7082e8d234',
  ),
  'pl-cs-sk': Pack('pl-cs-sk', 31813790, '571550b959e5214de3d8426db75cf108eda63bb532795200c32f0838fbb91849'),
  'ro-sq': Pack('ro-sq', 36809390, '3ded1e7a2330cf38ebabbf1521d90f91ab6f3c32fbf01be009910fc190546d91'),
  'ta-te-kn-ml': Pack('ta-te-kn-ml', 38749394, '650a602c38c3472f0edc7aed79419fa059dc1b8887dc2e49e2333503add04853'),
  'tg': Pack('tg', 36742404, '33eaf337b15c98673606e8865be06aa5847c329aed16fd623ac80cdf46592785'),
  'th-lo': Pack('th-lo', 36804890, 'eb8454822468b5d6b84846cd51ad92b1714278d435cefb818f8b43de68916e5c'),
  'tk': Pack('tk', 36778359, '17c8a03f92f6a80f3d20536fea81b685b8fe801f7b2226c767cf0f27fb27c967'),
  'tr-az': Pack('tr-az', 31313514, '84120b4649fa4d0d44888ef149d03cac9e4cdfd895d3dd17739f07cc63c85f67'),
  'tt-ba': Pack('tt-ba', 37754690, 'ef115fb5378a2dfed47504c39383fb64a57561fdc417044e1732a2959b7feb7c'),
  'uz': Pack('uz', 34192850, '525696fb30a35ca5adb5615faec55553f451b9c2aa5401b33fa15bec2ae833b6'),
  'vi': Pack('vi', 36794081, '3181dd5e2382c447fb09e204b90dd43f5cf93d44dab32ee20bb2b162cee139bb'),
  'yue': Pack('yue', 39728127, '8e7cce5aed5c546930259bb7f0eb5073b72194c2a403775b5b30e00c32fec29e'),
  'zh': Pack('zh', 37248441, '5c381dab6ed388ac485c957835e3fe0d67edaebf00c98163b0666dabab478eea'),
};

const languages = <Lang>[
  Lang('vi', 'vi', 'Vietnamese', 'Tiếng Việt', 'Tiếng Việt'),
  Lang('en', 'en-ru-uk', 'English', 'Tiếng Anh', 'English'),
  Lang('ru', 'en-ru-uk', 'Russian', 'Tiếng Nga', 'Русский'),
  Lang('uk', 'en-ru-uk', 'Ukrainian', 'Tiếng Ukraina', 'Українська'),
  Lang('es', 'en-es-it-pt', 'Spanish', 'Tiếng Tây Ban Nha', 'Español'),
  Lang('it', 'en-es-it-pt', 'Italian', 'Tiếng Ý', 'Italiano'),
  Lang('pt', 'en-es-it-pt', 'Portuguese', 'Tiếng Bồ Đào Nha', 'Português'),
  Lang('fr', 'fr-de', 'French', 'Tiếng Pháp', 'Français'),
  Lang('de', 'fr-de', 'German', 'Tiếng Đức', 'Deutsch'),
  Lang('zh-Hans', 'zh', 'Chinese (Simplified)', 'Tiếng Trung (giản thể)', '中文（简体）'),
  Lang('zh-Hant', 'zh', 'Chinese (Traditional)', 'Tiếng Trung (phồn thể)', '中文（繁體）'),
  Lang('yue', 'yue', 'Cantonese', 'Tiếng Quảng Đông', '粵語'),
  Lang('ja', 'ja', 'Japanese', 'Tiếng Nhật', '日本語'),
  Lang('ko', 'ko', 'Korean', 'Tiếng Hàn', '한국어'),
  Lang('th', 'th-lo', 'Thai', 'Tiếng Thái', 'ไทย'),
  Lang('lo', 'th-lo', 'Lao', 'Tiếng Lào', 'ລາວ'),
  Lang('km', 'en-km', 'Khmer', 'Tiếng Khmer', 'ខ្មែរ'),
  Lang('my', 'my', 'Burmese', 'Tiếng Miến Điện', 'မြန်မာ'),
  Lang('id', 'id-ms', 'Indonesian', 'Tiếng Indonesia', 'Bahasa Indonesia'),
  Lang('ms', 'id-ms', 'Malay', 'Tiếng Mã Lai', 'Bahasa Melayu'),
  Lang('hi', 'hi-mr-ur', 'Hindi', 'Tiếng Hindi', 'हिन्दी'),
  Lang('mr', 'hi-mr-ur', 'Marathi', 'Tiếng Marathi', 'मराठी'),
  Lang('ur', 'hi-mr-ur', 'Urdu', 'Tiếng Urdu', 'اردو'),
  Lang('bn', 'bn', 'Bengali', 'Tiếng Bengal', 'বাংলা'),
  Lang('gu', 'gu-bn-pa-si-or-as', 'Gujarati', 'Tiếng Gujarat', 'ગુજરાતી'),
  Lang('pa', 'gu-bn-pa-si-or-as', 'Punjabi', 'Tiếng Punjab', 'ਪੰਜਾਬੀ'),
  Lang('si', 'gu-bn-pa-si-or-as', 'Sinhala', 'Tiếng Sinhala', 'සිංහල'),
  Lang('or', 'gu-bn-pa-si-or-as', 'Odia', 'Tiếng Odia', 'ଓଡ଼ିଆ'),
  Lang('as', 'gu-bn-pa-si-or-as', 'Assamese', 'Tiếng Assam', 'অসমীয়া'),
  Lang('ta', 'ta-te-kn-ml', 'Tamil', 'Tiếng Tamil', 'தமிழ்'),
  Lang('te', 'ta-te-kn-ml', 'Telugu', 'Tiếng Telugu', 'తెలుగు'),
  Lang('kn', 'ta-te-kn-ml', 'Kannada', 'Tiếng Kannada', 'ಕನ್ನಡ'),
  Lang('ml', 'ta-te-kn-ml', 'Malayalam', 'Tiếng Malayalam', 'മലയാളം'),
  Lang('ar', 'ar', 'Arabic', 'Tiếng Ả Rập', 'العربية'),
  Lang('fa', 'fa', 'Persian', 'Tiếng Ba Tư', 'فارسی'),
  Lang('he', 'he', 'Hebrew', 'Tiếng Do Thái', 'עברית', beta: true),
  Lang('tr', 'tr-az', 'Turkish', 'Tiếng Thổ Nhĩ Kỳ', 'Türkçe'),
  Lang('az', 'tr-az', 'Azerbaijani', 'Tiếng Azerbaijan', 'Azərbaycan dili'),
  Lang('ku-Kurmanji', 'ku', 'Kurdish (Kurmanji)', 'Tiếng Kurd (Kurmanji)', 'Kurmancî'),
  Lang('ku-Sorani', 'ku', 'Kurdish (Sorani)', 'Tiếng Kurd (Sorani)', 'کوردیی ناوەندی', beta: true),
  Lang('am', 'am', 'Amharic', 'Tiếng Amhara', 'አማርኛ', beta: true),
  Lang('pl', 'pl-cs-sk', 'Polish', 'Tiếng Ba Lan', 'Polski'),
  Lang('cs', 'pl-cs-sk', 'Czech', 'Tiếng Séc', 'Čeština'),
  Lang('sk', 'pl-cs-sk', 'Slovak', 'Tiếng Slovakia', 'Slovenčina'),
  Lang('bg', 'bg-sr-hr-bs-sl-mk', 'Bulgarian', 'Tiếng Bulgaria', 'Български'),
  Lang('sr', 'bg-sr-hr-bs-sl-mk', 'Serbian (Cyrillic)', 'Tiếng Serbia (Kirin)', 'Српски'),
  Lang('sr_latn', 'bg-sr-hr-bs-sl-mk', 'Serbian (Latin)', 'Tiếng Serbia (Latinh)', 'Srpski'),
  Lang('hr', 'bg-sr-hr-bs-sl-mk', 'Croatian', 'Tiếng Croatia', 'Hrvatski'),
  Lang('bs', 'bg-sr-hr-bs-sl-mk', 'Bosnian', 'Tiếng Bosnia', 'Bosanski'),
  Lang('sl', 'bg-sr-hr-bs-sl-mk', 'Slovenian', 'Tiếng Slovenia', 'Slovenščina'),
  Lang('mk', 'bg-sr-hr-bs-sl-mk', 'Macedonian', 'Tiếng Macedonia', 'Македонски'),
  Lang('be', 'be', 'Belarusian', 'Tiếng Belarus', 'Беларуская'),
  Lang('ro', 'ro-sq', 'Romanian', 'Tiếng Romania', 'Română'),
  Lang('sq', 'ro-sq', 'Albanian', 'Tiếng Albania', 'Shqip'),
  Lang('el', 'el', 'Greek', 'Tiếng Hy Lạp', 'Ελληνικά'),
  Lang('hu', 'hu-fi-et', 'Hungarian', 'Tiếng Hungary', 'Magyar'),
  Lang('fi', 'hu-fi-et', 'Finnish', 'Tiếng Phần Lan', 'Suomi'),
  Lang('et', 'hu-fi-et', 'Estonian', 'Tiếng Estonia', 'Eesti'),
  Lang('lt', 'lt-lv', 'Lithuanian', 'Tiếng Litva', 'Lietuvių'),
  Lang('lv', 'lt-lv', 'Latvian', 'Tiếng Latvia', 'Latviešu'),
  Lang('nl', 'nl-sv-no-da-is-af', 'Dutch', 'Tiếng Hà Lan', 'Nederlands'),
  Lang('sv', 'nl-sv-no-da-is-af', 'Swedish', 'Tiếng Thụy Điển', 'Svenska'),
  Lang('no-Bokmål', 'nl-sv-no-da-is-af', 'Norwegian (Bokmål)', 'Tiếng Na Uy (Bokmål)', 'Norsk bokmål'),
  Lang('no-Nynorsk', 'nl-sv-no-da-is-af', 'Norwegian (Nynorsk)', 'Tiếng Na Uy (Nynorsk)', 'Norsk nynorsk'),
  Lang('da', 'nl-sv-no-da-is-af', 'Danish', 'Tiếng Đan Mạch', 'Dansk', beta: true),
  Lang('is', 'nl-sv-no-da-is-af', 'Icelandic', 'Tiếng Iceland', 'Íslenska'),
  Lang('af', 'nl-sv-no-da-is-af', 'Afrikaans', 'Tiếng Afrikaans', 'Afrikaans', beta: true),
  Lang('ka', 'ka-hy', 'Georgian', 'Tiếng Gruzia', 'ქართული'),
  Lang('hy', 'ka-hy', 'Armenian', 'Tiếng Armenia', 'Հայերեն'),
  Lang('kk', 'kk-ky', 'Kazakh', 'Tiếng Kazakh', 'Қазақ тілі'),
  Lang('ky', 'kk-ky', 'Kyrgyz', 'Tiếng Kyrgyz', 'Кыргызча'),
  Lang('uz-Latn', 'uz', 'Uzbek (Latin)', 'Tiếng Uzbek (Latinh)', 'Oʻzbekcha', beta: true),
  Lang('uz-Cyrl', 'uz', 'Uzbek (Cyrillic)', 'Tiếng Uzbek (Kirin)', 'Ўзбекча', beta: true),
  Lang('tg', 'tg', 'Tajik', 'Tiếng Tajik', 'Тоҷикӣ'),
  Lang('tk', 'tk', 'Turkmen', 'Tiếng Turkmen', 'Türkmençe'),
  Lang('mn', 'mn', 'Mongolian', 'Tiếng Mông Cổ', 'Монгол'),
  Lang('tt', 'tt-ba', 'Tatar', 'Tiếng Tatar', 'Татарча'),
  Lang('ba', 'tt-ba', 'Bashkir', 'Tiếng Bashkir', 'Башҡортса'),
];

/// Pack -> codes of the languages it holds.
final Map<String, List<String>> packsLangs = () {
  final m = <String, List<String>>{};
  for (final l in languages) {
    (m[l.pack] ??= []).add(l.code);
  }
  return m;
}();

Lang? langByCode(String code) {
  for (final l in languages) {
    if (l.code == code) return l;
  }
  return null;
}
