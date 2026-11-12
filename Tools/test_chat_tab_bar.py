#!/usr/bin/env python3
"""Таб-бар не показывается на экранах чата: статическая проверка, без симулятора.

Владелец 12.11.2026: на экране чата пилюля вкладок остаётся снизу и налезает на
панель ввода — низ поля ввода и кнопки перекрыты. Раньше скрытие панели
целиком зависело от глубины пути вкладки в оболочке (`RootShellView`), а сами
экраны чата ничего о себе не сообщали. Теперь экраны чата с панелью ввода
(комната роли, сессия владельца, чат задачи) сами прячут системную панель и
сообщают об этом оболочке.

Проверка читает исходники: у экранов чата обязано стоять
`.toolbar(.hidden, for: .tabBar)`, состояние раздела — отдавать признак
`hidesTabBar`, а оболочка — учитывать его при скрытии панели.
"""
from pathlib import Path
import sys

root = Path(__file__).resolve().parents[1]

CHAT_SCREENS = (
    'Sources/Features/Roles/RoleChatRoomScreen.swift',
    'Sources/Features/Sessions/OwnerSessionScreen.swift',
    'Sources/Features/Tasks/TaskChatSheet.swift',
)
STATE = 'Sources/Features/Roles/ChatSectionState.swift'
SHELL = 'Sources/App/Navigation/RootShellView.swift'

problems: list[str] = []

for relative in CHAT_SCREENS:
    path = root / relative
    if not path.exists():
        problems.append(f'{relative}: файла нет')
        continue
    if '.toolbar(.hidden, for: .tabBar)' not in path.read_text():
        problems.append(f'{relative}: панель вкладок не прячется — нет .toolbar(.hidden, for: .tabBar)')

state_path = root / STATE
if not state_path.exists():
    problems.append(f'{STATE}: файла нет')
else:
    state = state_path.read_text()
    if 'var hidesTabBar' not in state:
        problems.append(f'{STATE}: нет признака hidesTabBar — оболочке нечем скрыть панель')
    if 'func setChatScreenOpen' not in state:
        problems.append(f'{STATE}: нет отметки «экран чата открыт»')

shell_path = root / SHELL
if not shell_path.exists():
    problems.append(f'{SHELL}: файла нет')
else:
    shell = shell_path.read_text()
    if 'ChatSectionState.shared.hidesTabBar' not in shell:
        problems.append(f'{SHELL}: скрытие панели не учитывает признак hidesTabBar')

if problems:
    print('RED: на экранах чата таб-бар остаётся')
    for problem in problems:
        print(' -', problem)
    sys.exit(1)

print('Таб-бар на экранах чата скрыт, панель ввода не перекрыта — OK')
