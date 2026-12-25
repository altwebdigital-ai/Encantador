import re, sys

KW_OPEN = {"function", "if", "do", "repeat"}   # for/while open via their 'do'


def tokens(src):
    i, n, line = 0, len(src), 1
    while i < n:
        c = src[i]
        if c == "\n":
            line += 1; i += 1; continue
        if c in " \t\r":
            i += 1; continue
        if src.startswith("--", i):
            m = re.match(r"--\[(=*)\[", src[i:])
            if m:
                end = src.find("]" + m.group(1) + "]", i)
                if end < 0: yield ("err", "unclosed long comment", line); return
                line += src.count("\n", i, end); i = end + len(m.group(1)) + 2
            else:
                j = src.find("\n", i); i = n if j < 0 else j
            continue
        m = re.match(r"\[(=*)\[", src[i:])
        if m:
            end = src.find("]" + m.group(1) + "]", i)
            if end < 0: yield ("err", "unclosed long string", line); return
            line += src.count("\n", i, end); i = end + len(m.group(1)) + 2
            yield ("str", None, line); continue
        if c in "\"'":
            j = i + 1
            while j < n and src[j] != c:
                if src[j] == "\\": j += 1
                if j < n and src[j] == "\n": yield ("err", "newline in string", line); return
                j += 1
            if j >= n: yield ("err", "unclosed string", line); return
            i = j + 1; yield ("str", None, line); continue
        m = re.match(r"[A-Za-z_][A-Za-z0-9_]*", src[i:])
        if m:
            yield ("name", m.group(0), line); i += len(m.group(0)); continue
        m = re.match(r"0[xX][0-9a-fA-F]+|\d+\.?\d*(?:[eE][+-]?\d+)?|\.\d+", src[i:])
        if m:
            yield ("num", None, line); i += len(m.group(0)); continue
        for op in ("...", "..", "==", "~=", "<=", ">=", "::"):
            if src.startswith(op, i):
                yield ("op", op, line); i += len(op); break
        else:
            yield ("op", c, line); i += 1


def check(path):
    src = open(path, encoding="utf-8").read()
    stack, errs = [], []
    prev = None
    pending_loop = 0           # 'for'/'while' waiting for their 'do'
    for kind, val, line in tokens(src):
        if kind == "err":
            errs.append(f"{path}:{line}: {val}"); break
        if kind == "name":
            if val in ("for", "while"):
                pending_loop += 1
            elif val == "do":
                if pending_loop: pending_loop -= 1
                stack.append(("do", line))
            elif val in ("function", "if", "repeat"):
                stack.append((val, line))
            elif val == "end":
                if not stack or stack[-1][0] not in ("do", "function", "if"):
                    errs.append(f"{path}:{line}: unexpected 'end' (open: {stack[-1] if stack else None})"); break
                stack.pop()
            elif val == "until":
                if not stack or stack[-1][0] != "repeat":
                    errs.append(f"{path}:{line}: unexpected 'until'"); break
                stack.pop()
            elif val in ("then", "else", "elseif"):
                if not stack or stack[-1][0] != "if":
                    errs.append(f"{path}:{line}: '{val}' outside if"); break
        elif kind == "op" and val in "([{":
            stack.append((val, line))
        elif kind == "op" and val in ")]}":
            want = {")": "(", "]": "[", "}": "{"}[val]
            if not stack or stack[-1][0] != want:
                errs.append(f"{path}:{line}: unexpected '{val}' (open: {stack[-1] if stack else None})"); break
            stack.pop()
        prev = (kind, val)
    if not errs and stack:
        errs.append(f"{path}: unclosed {stack[-1]}")
    return errs


bad = 0
for p in sys.argv[1:]:
    e = check(p)
    for x in e: print(x)
    bad += len(e)
print("OK" if not bad else f"{bad} problem(s)")
