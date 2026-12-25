"""Copia o Encantador para a pasta de addons do jogo: so o que o jogo carrega.

usage: python tools/instalar.py "<...>/Interface/AddOns"
Sai com erro se o destino tiver arquivo que nao e deste addon.
"""
import filecmp, os, shutil, sys

def main():
    here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    dest = os.path.join(sys.argv[1], 'Encantador')
    want = ['Encantador.toc', 'Encantador_Camelot.toc', 'Bindings.xml', 'CHANGELOG.md']
    for line in open(os.path.join(here, 'Encantador.toc'), encoding='utf-8'):
        line = line.strip()
        if line and not line.startswith('#'):
            want.append(line.replace('\\', '/'))
    want += ['Art/' + n for n in sorted(os.listdir(os.path.join(here, 'Art'))) if n.endswith('.tga')]
    missing = [w for w in want if not os.path.isfile(os.path.join(here, w))]
    if missing:
        sys.exit('faltam arquivos: ' + ', '.join(missing))
    keep = {os.path.normcase(os.path.normpath(w)) for w in want}
    if os.path.isdir(dest):
        for root, _, names in os.walk(dest):
            for n in names:
                rel = os.path.relpath(os.path.join(root, n), dest)
                if os.path.normcase(rel) not in keep:
                    print('aviso: sobra no destino (nao apaguei): ' + rel)
    for w in want:
        to = os.path.join(dest, w)
        os.makedirs(os.path.dirname(to), exist_ok=True)
        shutil.copyfile(os.path.join(here, w), to)
    bad = [w for w in want if not filecmp.cmp(os.path.join(here, w), os.path.join(dest, w), shallow=False)]
    if bad:
        sys.exit('copia diferente: ' + ', '.join(bad))
    print('%d arquivos copiados e conferidos em %s' % (len(want), dest))

if __name__ == '__main__':
    main()
