"""One-off: turn the old bilingual lib/l10n.dart into assets/l10n/{en,vi}.json (keyed templates)."""
import json, re, sys
src = open('lib/l10n.dart', encoding='utf-8').read()
lit = r"'((?:[^'\\]|\\.)*)'"
pat = re.compile(r"String get (\w+) =>\s*_\(\s*" + lit + r",\s*" + lit + r",?\s*\);", re.S)
un = lambda s: s.replace("\\'", "'")
en, vi = {}, {}
for m in pat.finditer(src):
    k, v, e = m.group(1), un(m.group(2)), un(m.group(3))
    assert '$' not in v + e, k
    vi[k], en[k] = v, e
P = lambda o, x: {'one': o, 'other': x}
param = {  # key: (vi, en)
  'recordingTitle': ('Ghi âm {date} {time}', 'Recording {date}, {time}'),
  'stRunning': ('Đang chép lời {pct}%', 'Transcribing {pct}%'),
  'stPaused': ('Tạm dừng · {pct}%', 'Paused · {pct}%'),
  'noResults': ('Không thấy “{q}” trong bản ghi nào.', 'No recording mentions “{q}”.'),
  'hits': (P('{n} kết quả', '{n} kết quả'), P('{n} result', '{n} results')),
  'listenFrom': ('Nghe từ {at}', 'Play from {at}'),
  'imported': (P('Đã nhập {n} file', 'Đã nhập {n} file'), P('Imported {n} file', 'Imported {n} files')),
  'markerN': ('Mốc {n}', 'Marker {n}'),
  'soundsLike': ('Nghe như {lang}', 'This sounds like {lang}'),
  'soundsLikeBody': (
    'Tự động chỉ nhận tiếng Việt, tiếng Anh và các ngôn ngữ đã tải. Tải {lang} ({size}, một lần) để chép đúng; sau đó chép lời tự bắt đầu.',
    'Detect only knows Vietnamese, English and languages you downloaded. Download {lang} ({size}, once) to transcribe it correctly; transcription starts by itself afterwards.'),
  'heardLang': ('Nghe ra {lang}, đã chọn sẵn', 'Sounds like {lang}, selected for you'),
  'downloadLangShort': ('Tải {lang}', 'Download {lang}'),
  'langPackNote': (
    'Cần tải gói ngôn ngữ một lần ({size}, cần mạng). Sau đó chép lời ngay trên máy, kể cả ở chế độ máy bay.',
    'Needs a one-time language download ({size}, needs internet). After that it runs on your iPhone, even in Airplane Mode.'),
  'downloadLang': ('Tải gói ngôn ngữ · {size}', 'Download language · {size}'),
  'downloadingLang': ('Đang tải gói ngôn ngữ · {pct}%', 'Downloading language · {pct}%'),
  'langsInPack': ('Gồm: {names}', 'Includes: {names}'),
  'deleteLangTitle': ('Xóa gói {name}?', 'Delete {name}?'),
  'estimate': ('Ước tính khoảng {time} trên iPhone này.', 'About {time} on this iPhone.'),
  'minutes': (P('{n} phút', '{n} phút'), P('{n} minute', '{n} minutes')),
  'transcribing': ('Đang chép lời · {pct}%', 'Transcribing · {pct}%'),
  'etaLeft': ('Còn khoảng {time}', 'About {time} left'),
  'savedUntil': ('Đã lưu phần chép lời đến {at} / {total}', 'Transcript saved up to {at} of {total}'),
  'matchOf': ('{i}/{n}', '{i} of {n}'),
  'speakerN': ('Người {key}', 'Speaker {key}'),
  'markersTitle': (P('{n} mốc', '{n} mốc'), P('{n} marker', '{n} markers')),
  'rangeLabel': ('{a} – {b} · {lines}', '{a} – {b} · {lines}'),
  'lines': (P('{n} dòng', '{n} dòng'), P('{n} line', '{n} lines')),
  'restored': (P('Đã khôi phục {n} bản ghi', 'Đã khôi phục {n} bản ghi'), P('Restored {n} recording', 'Restored {n} recordings')),
  'unlockFor': ('Mở khóa với {price}', 'Unlock for {price}'),
  'proBenefit1': ('Chép lời không giới hạn bản ghi, tiếng Việt và tiếng Anh', 'Transcribe as many recordings as you like, Vietnamese and English'),
  'proBenefit2': ('Xuất TXT, SRT và clip âm thanh kèm chữ', 'Export TXT, SRT and audio clips with their text'),
  'proBenefit3': ('Mọi thứ chạy trên iPhone, không tài khoản, không thuê bao', 'Everything runs on your iPhone: no account, no subscription'),
  'micUsage': ('Voxlace cần micro để ghi âm và chép lời ngay trên iPhone. Bản ghi chỉ lưu trên máy.',
               'Voxlace records audio so it can transcribe it on your iPhone. Recordings stay on the device.'),
}
for k, (v, e) in param.items():
    vi[k], en[k] = v, e
print(len(en), 'keys', file=sys.stderr)
for name, d in (('en', en), ('vi', vi)):
    with open(f'assets/l10n/{name}.json', 'w', encoding='utf-8') as f:
        json.dump({'strings': d}, f, ensure_ascii=False, indent=1)
        f.write('\n')
print(' '.join(en))
