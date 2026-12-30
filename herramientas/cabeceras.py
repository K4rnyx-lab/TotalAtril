#!/usr/bin/env python3
"""Pone el aviso de autoría en los archivos propios que no lo tengan. Los de otros autores no se tocan."""
import pathlib
import subprocess

AVISO = ('SPDX-FileCopyrightText: 2026 KnX', 'SPDX-License-Identifier: GPL-3.0-or-later',
         'Parte de TotalAtril, creado por KnX & Claude (Anthropic): https://github.com/K4rnyx-lab/TotalAtril (condiciones de procedencia en AVISO.txt)')
SITIOS = ('app/lib/', 'app/test/', 'app/android/app/src/main/kotlin/', 'app/nativo/', 'herramientas/')
DE_OTROS = ('app/nativo/codec/', 'app/nativo/miniaudio.h')
raiz = pathlib.Path(__file__).resolve().parent.parent

for n in subprocess.check_output(['git', 'ls-files', '-co', '--exclude-standard'], cwd=raiz, text=True).splitlines():
    p = raiz / n
    marca = {'.dart': '//', '.kt': '//', '.cpp': '//', '.js': '//', '.py': '#'}.get(p.suffix)
    if not marca or not n.startswith(SITIOS) or n.startswith(DE_OTROS):
        continue
    s = p.read_text(encoding='utf-8')
    if 'SPDX-License-Identifier' in s[:600]:
        continue
    aviso = ''.join(f'{marca} {x}\n' for x in AVISO) + '\n'
    primera, resto = s.split('\n', 1) if s.startswith('#!') else ('', s)
    p.write_text((primera + '\n' if primera else '') + aviso + resto, encoding='utf-8')
    print(n)
