"""assets/l10n/*.json -> ios/Runner/<code>.lproj/InfoPlist.strings, CFBundleLocalizations, Xcode variant group.
Idempotent; run after adding or changing a UI language."""
import hashlib, json, os, re
D = 'assets/l10n'
codes = sorted(f[:-5] for f in os.listdir(D) if f.endswith('.json'))
codes = ['en', 'vi'] + [c for c in codes if c not in ('en', 'vi')]
esc = lambda s: s.replace('\\', '\\\\').replace('"', '\\"')
for c in codes:
    s = json.load(open(f'{D}/{c}.json', encoding='utf-8'))['strings']
    os.makedirs(f'ios/Runner/{c}.lproj', exist_ok=True)
    with open(f'ios/Runner/{c}.lproj/InfoPlist.strings', 'w', encoding='utf-8') as f:
        f.write(f'"CFBundleDisplayName" = "Voxlace";\n"NSMicrophoneUsageDescription" = "{esc(s["micUsage"])}";\n')
# Info.plist
p = 'ios/Runner/Info.plist'
t = open(p, encoding='utf-8').read()
arr = ''.join(f'\t\t<string>{c}</string>\n' for c in codes)
t = re.sub(r'(<key>CFBundleLocalizations</key>\s*<array>\n).*?(\t</array>)', lambda m: m.group(1) + arr + m.group(2), t, flags=re.S)
open(p, 'w', encoding='utf-8').write(t)
# Xcode project
p = 'ios/Runner.xcodeproj/project.pbxproj'
x = open(p, encoding='utf-8').read()
q = lambda c: f'"{c}"' if '-' in c else c
fid = lambda c: hashlib.md5(f'voxlace-infoplist-{c}'.encode()).hexdigest()[:24].upper()
grp = re.search(r'A7EB5AA42CCB05E497DB22DC /\* InfoPlist.strings \*/ = \{\s*isa = PBXVariantGroup;\s*children = \((.*?)\);', x, re.S)
for c in codes:
    if f'path = {c}.lproj/InfoPlist.strings;' in x or f'path = "{c}.lproj/InfoPlist.strings";' in x:
        continue
    i = fid(c)
    ref = f'\t\t{i} /* {c} */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = {q(c)}; path = "{c}.lproj/InfoPlist.strings"; sourceTree = "<group>"; }};\n'
    x = x.replace('/* End PBXFileReference section */', ref + '/* End PBXFileReference section */')
    grp = re.search(r'(A7EB5AA42CCB05E497DB22DC /\* InfoPlist.strings \*/ = \{\s*isa = PBXVariantGroup;\s*children = \()(.*?)(\s*\);)', x, re.S)
    x = x[:grp.end(2)] + f'\n\t\t\t\t{i} /* {c} */,' + x[grp.end(2):]
kr = re.search(r'knownRegions = \((.*?)\);', x, re.S)
have = set(s.strip().strip('"') for s in kr.group(1).split(',') if s.strip())
add = [c for c in codes if c not in have]
if add:
    x = x[:kr.end(1)] + ''.join(f'\t\t\t\t{q(c)},\n' for c in add) + x[kr.end(1):]
open(p, 'w', encoding='utf-8').write(x)
print(len(codes), 'languages')
