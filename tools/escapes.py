import re, sys
STR = re.compile(r'"((?:[^"\\\n]|\\.)*)"|\'((?:[^\'\\\n]|\\.)*)\'')
bad = 0
for f in sys.argv[1:]:
    for i, l in enumerate(open(f, encoding="utf-8"), 1):
        for m in STR.finditer(l):
            body = m.group(1) if m.group(1) is not None else m.group(2)
            for e in re.finditer(r"\\(.)", body):
                if e.group(1) not in "abfnrtv\\\"'0123456789xz":
                    print(f, i, l.strip()[:100]); bad += 1
print("bad escapes:", bad)
