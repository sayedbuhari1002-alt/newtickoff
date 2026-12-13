part of 'app_state.dart';

extension _JournalCommands on _Change {
  Future<void> saveNote(Note note) async {
    await _repo.upsertNote(note);
    final AppData data = _current;
    final List<Note> list = List<Note>.of(data.notes);
    final int i = list.indexWhere((Note n) => n.id == note.id);
    if (i >= 0) {
      final previous=list[i];
      orphans.addAll([...previous.photoPaths,...previous.audioPaths,...previous.videoPaths]);
      list[i] = note;
    } else {
      list.add(note);
    }
    _current = (data.copyWith(notes: list));
  }

  Future<void> deleteNote(String noteId) async {
    for(final old in _current.notes.where((n)=>n.id==noteId)){
      orphans.addAll([...old.photoPaths,...old.audioPaths,...old.videoPaths]);
    }
    await _repo.deleteNote(noteId);
    final AppData data = _current;
    _current = (
      data.copyWith(notes: data.notes.where((Note n) => n.id != noteId).toList())
    );
  }
}
