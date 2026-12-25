# Roda os testes Lua fora do jogo (precisa: pip install lupa).
#   python -I tests/run.py <pasta do addon>                 -> todos (tests/t_*.lua)
#   python -I tests/run.py <pasta do addon> tests/t_core.lua -> um
# Sai com codigo 1 se algum teste falhar.
import glob, os, sys
import lupa

base = sys.argv[1].replace('\\', '/').rstrip('/') + '/'
tests = sys.argv[2:] or sorted(
    os.path.relpath(p, base).replace('\\', '/') for p in glob.glob(base + 'tests/t_*.lua'))
failed = 0
for t in tests:
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    L.globals().arg = L.table_from([base])
    try:
        L.execute(open(base + t, encoding='utf-8').read())
    except Exception as e:  # erro de Lua ou conferencia que falhou
        failed += 1
        print('FALHOU %s: %s' % (t, e))
print('%d arquivo(s), %d com falha' % (len(tests), failed))
sys.exit(1 if failed else 0)
