import 'package:flutter_test/flutter_test.dart';
import 'package:my_notes/main.dart';

void main() {
  test('Note should save and restore correctly', () {
    final note = Note(
      id: 'note_001',
      title: 'My First Note',
      folder: 'Personal',
      content: [
        {'insert': 'Hello My Notes!\n'},
      ],
      updatedAt: DateTime(2026, 12, 19),
    );

    final restored = Note.fromJson(note.toJson());

    expect(restored.id, 'note_001');
    expect(restored.title, 'My First Note');
    expect(restored.folder, 'Personal');
    expect(restored.content, note.content);
  });
}
