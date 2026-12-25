"""Heuristic check for widget/API method names that do not exist.

The offline mock accepts any capitalised method on a frame, so a typo such as
frame:SetJustfyH() passes the tests and breaks in game.  This tool collects
every `:Name(` call in our Lua files and reports the names that are neither
  * defined somewhere in this project (function X:Name / X.Name = / Name = function), nor
  * used by any other installed add-on (they run in the real client), nor
  * in the small extra list below.
A reported name is not always wrong: look at each one.

usage: python tools/widgetapi.py <addons dir> <file.lua> [...]
"""
import os, re, sys

CALL = re.compile(r'[:]([A-Za-z_][A-Za-z0-9_]*)\s*[\(\{"\']')
DEFS = [
    re.compile(r'function\s+[A-Za-z_][A-Za-z0-9_.]*[:.]([A-Za-z_][A-Za-z0-9_]*)\s*\('),
    re.compile(r'[.\s]([A-Za-z_][A-Za-z0-9_]*)\s*=\s*function\b'),
    re.compile(r'\[\s*"([A-Za-z_][A-Za-z0-9_]*)"\s*\]\s*=\s*function\b'),
]
EXTRA = set("""
format rep sub gsub gmatch match find len lower upper byte char reverse
""".split())

def strip(src):
    src = re.sub(r'--\[(=*)\[.*?\]\1\]', '', src, flags=re.S)
    src = re.sub(r'--[^\n]*', '', src)
    src = re.sub(r'"(?:\\.|[^"\\\n])*"', '""', src)
    src = re.sub(r"'(?:\\.|[^'\\\n])*'", "''", src)
    return src

def read(path):
    with open(path, encoding='utf-8', errors='replace') as f:
        return f.read()

def main():
    addons, files = sys.argv[1], sys.argv[2:]
    here = os.path.abspath('.')
    known = set(EXTRA)
    for root, _, names in os.walk(addons):
        if os.path.abspath(root).startswith(here):
            continue
        for n in names:
            if n.lower().endswith('.lua'):
                try:
                    known.update(CALL.findall(strip(read(os.path.join(root, n)))))
                except OSError:
                    pass
    ours = set()
    for root, _, names in os.walk(here):
        if os.sep + '.git' in root:
            continue
        for n in names:
            if n.lower().endswith('.lua'):
                raw = read(os.path.join(root, n))
                for d in DEFS:
                    ours.update(d.findall(raw))
    bad = 0
    for path in files:
        src = strip(read(path))
        for i, line in enumerate(src.split('\n'), 1):
            for name in CALL.findall(line):
                if name not in known and name not in ours:
                    print('%s:%d: %s' % (path, i, name))
                    bad += 1
    print('nomes a conferir: %d' % bad)
    return 0

if __name__ == '__main__':
    sys.exit(main())
