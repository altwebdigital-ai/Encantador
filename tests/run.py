# Roda os testes Lua fora do jogo (precisa: pip install lupa).
#   python -I tests/run.py <pasta do addon>                 -> todos (tests/t_*.lua)
#   python -I tests/run.py <pasta do addon> tests/t_core.lua -> um
# Cada arquivo roda no seu proprio processo, varios ao mesmo tempo (metade dos nucleos).
# Sai com codigo 1 se algum teste falhar.
import glob, os, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor


def run_one(base, t):
    import lupa
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    L.globals().arg = L.table_from([base])
    try:
        L.execute(open(base + t, encoding='utf-8').read())
    except Exception as e:  # erro de Lua ou conferencia que falhou
        sys.stdout.flush()
        print('FALHOU %s: %s' % (t, e))
        return 1
    return 0


def child(base, t):
    began = time.time()
    r = subprocess.run([sys.executable, '-I', os.path.abspath(__file__), '--um', base, t],
                       stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    out = r.stdout.decode('utf-8', 'replace')
    if r.returncode and 'FALHOU' not in out:
        out += 'FALHOU %s: o processo saiu com codigo %d\n' % (t, r.returncode)
    return r.returncode, out, time.time() - began, t


def main():
    for s in (sys.stdout, sys.stderr):
        s.reconfigure(encoding='utf-8', errors='replace')
    if sys.argv[1] == '--um':
        return run_one(sys.argv[2], sys.argv[3])
    base = sys.argv[1].replace('\\', '/').rstrip('/') + '/'
    tests = sys.argv[2:] or sorted(
        os.path.relpath(p, base).replace('\\', '/') for p in glob.glob(base + 'tests/t_*.lua'))
    failed = 0
    with ThreadPoolExecutor(max(1, (os.cpu_count() or 2) // 2)) as pool:
        # os maiores comecam primeiro; o resultado sai na ordem pedida
        jobs = {t: pool.submit(child, base, t)
                for t in sorted(tests, key=lambda t: -os.path.getsize(base + t) if os.path.exists(base + t) else 0)}
        done = []
        for t in tests:
            code, out, took, name = jobs[t].result()
            done.append((took, name))
            failed += 1 if code else 0
            sys.stdout.write(out)
            sys.stdout.flush()
    slow = [d for d in sorted(done, reverse=True) if d[0] >= 10][:5]
    if slow:
        print('mais demorados: ' + ', '.join('%s %.0fs' % (n, s) for s, n in slow))
    print('%d arquivo(s), %d com falha' % (len(tests), failed))
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
