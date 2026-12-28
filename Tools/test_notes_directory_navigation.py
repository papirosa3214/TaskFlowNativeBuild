#!/usr/bin/env python3
"""Регрессия: редактор принадлежит экрану, из которого открыт."""
from pathlib import Path

screen = (Path(__file__).resolve().parents[1] / 'Sources/Features/Knowledge/NotesScreen.swift').read_text()
home, directory = screen.split('private struct NotesDirectoryPage: View {', 1)
directory = directory.split('private struct NotebookResearchScreen: View {', 1)[0]
assert 'let createNoteAndNavigate: @MainActor' not in directory, 'Создание из списка не должно открывать редактор на родительском экране'
assert 'NavigationLink(value: AppRoute.noteEditor' not in directory, 'Переход по корневому NavigationPath открывает редактор за локальным destination'
assert '@State private var openedNoteID: String?' in directory
assert '.navigationDestination(item: $openedNoteID)' in directory
assert 'NoteEditorScreen(noteID: id)' in directory
assert 'Button { openNote(note.id) }' in directory
assert 'guard openedNoteID == nil' in directory
assert 'if let id = await viewModel.createNote() { openNote(id) }' in directory
assert 'guard !isCreatingNote' in directory
assert 'NotesDirectoryPage(viewModel: viewModel, materials: false, reload: reload)' in home
print('PASS: открытие и создание заметки принадлежат текущему экрану, повторный переход блокируется')
