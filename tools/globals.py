"""Lists the global names each Lua file reads or writes (names not declared
local in an enclosing scope). Scope tracking: function/do/then/repeat open a
block; end/until close it; `local`, function parameters and for-loop
variables declare names in the current block.

usage: globals.py [--known known.txt] files...
Prints file: name (lines) for globals not in the known list."""
import re, sys
sys.path.insert(0, __import__('os').path.dirname(__file__))
_argv = sys.argv
sys.argv = sys.argv[:1]
from luacheck import tokens
sys.argv = _argv

LUA_STD = set("""_G _VERSION assert collectgarbage error getmetatable ipairs load loadstring next pairs pcall print rawequal
rawget rawset select setmetatable tonumber tostring type unpack xpcall math string table os bit coroutine debug
strtrim strsplit strjoin strlower strupper format tinsert tremove wipe date time gsub strfind strmatch floor ceil abs max min
sort getn""".split())


def analyse(path):
    toks = [t for t in tokens(open(path, encoding='utf-8').read()) if t[0] != 'err']
    scopes = [set()]
    pending_for = []       # names declared by a `for` until its `do`
    out = {}
    i = 0
    n = len(toks)

    def declared(name):
        return any(name in s for s in scopes)

    def tok(k):
        return toks[k] if 0 <= k < n else (None, None, 0)

    brace_depth = 0
    while i < n:
        kind, val, line = toks[i]
        if kind == 'op' and val == '{':
            brace_depth += 1
        elif kind == 'op' and val == '}':
            brace_depth -= 1
        if kind == 'name':
            if val == 'local':
                nk, nv, _ = tok(i + 1)
                if nv == 'function':
                    scopes[-1].add(tok(i + 2)[1])
                    i += 1          # let the `function` branch read the parameters
                    continue
                # local a, b, c = ...   (names declared after the expression)
                names = []
                j = i + 1
                while tok(j)[0] == 'name':
                    names.append(tok(j)[1])
                    if tok(j + 1)[1] == ',':
                        j += 2
                    else:
                        j += 1
                        break
                # the right side is evaluated before the names exist: scan it
                # normally by moving on, then declare at the next statement.
                # Simplification: declare now (self-reference in `local x = x` is rare).
                for nm in names:
                    scopes[-1].add(nm)
                i = j
                continue
            if val == 'function':
                # function a.b:c(params) / function name(params) / function(params)
                j = i + 1
                fname = []
                while tok(j)[0] == 'name' or tok(j)[1] in ('.', ':'):
                    fname.append(tok(j))
                    j += 1
                if fname and fname[0][0] == 'name' and len(fname) == 1:
                    # `function name()` assigns a global unless declared
                    nm = fname[0][1]
                    if not declared(nm):
                        out.setdefault(nm, []).append(fname[0][2])
                elif fname:
                    base = fname[0][1]
                    if not declared(base):
                        out.setdefault(base, []).append(fname[0][2])
                is_method = any(t[1] == ':' for t in fname)
                scopes.append(set(['self']) if is_method else set())
                # params
                if tok(j)[1] == '(':
                    j += 1
                    while tok(j)[1] != ')' and j < n:
                        if tok(j)[0] == 'name':
                            scopes[-1].add(tok(j)[1])
                        j += 1
                    i = j + 1
                    continue
                i = j
                continue
            if val == 'for':
                j = i + 1
                names = []
                while tok(j)[0] == 'name' and tok(j)[1] not in ('in',):
                    names.append(tok(j)[1])
                    if tok(j + 1)[1] == ',':
                        j += 2
                    else:
                        j += 1
                        break
                pending_for.append(names)
                i = j
                continue
            if val == 'do':
                s = set()
                if pending_for:
                    s.update(pending_for.pop())
                scopes.append(s)
                i += 1
                continue
            if val in ('then', 'repeat'):
                scopes.append(set())
                i += 1
                continue
            if val in ('else', 'elseif'):
                if len(scopes) > 1:
                    scopes.pop()
                if val == 'else':  # elseif: its own 'then' opens the new scope
                    scopes.append(set())
                i += 1
                continue
            if val in ('end', 'until'):
                if len(scopes) > 1:
                    scopes.pop()
                i += 1
                continue
            if val in ('while', 'if', 'in', 'and', 'or', 'not', 'nil', 'true', 'false', 'return', 'break', 'goto'):
                i += 1
                continue
            prev = tok(i - 1)
            nxt = tok(i + 1)
            if prev[1] in ('.', ':'):
                i += 1
                continue
            # table key: { key = value } / , key = value
            if brace_depth > 0 and nxt[1] == '=' and prev[1] in ('{', ',', ';'):
                i += 1
                continue
            if not declared(val):
                out.setdefault(val, []).append(line)
        i += 1
    return out


def main():
    args = sys.argv[1:]
    known = set(LUA_STD)
    if args and args[0] == '--known':
        known |= set(open(args[1]).read().split())
        args = args[2:]
    for p in args:
        g = analyse(p)
        for name in sorted(g):
            if name in known:
                continue
            print(f"{p}: {name} {sorted(set(g[name]))[:6]}")


main()
