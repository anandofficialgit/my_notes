import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyNotesApp());
}

// --------------------------------------------------
// NOTE MODEL
// --------------------------------------------------

class Note {
  final String id;
  final String title;
  final String folder;
  final List<dynamic> content;
  final DateTime updatedAt;

  Note({
    required this.id,
    required this.title,
    required this.folder,
    required this.content,
    required this.updatedAt,
  });

  factory Note.fromJson(Map<String, dynamic> json) {
    return Note(
      id: json['id'],
      title: json['title'],
      folder: json['folder'],
      content: List<dynamic>.from(json['content']),
      updatedAt: DateTime.parse(json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'folder': folder,
      'content': content,
      'updatedAt': updatedAt.toIso8601String(),
    };
  }
}

// --------------------------------------------------
// STORAGE SERVICE
// --------------------------------------------------

class StorageService {
  static const String defaultFolder = 'General';

  Future<Directory> get notesDirectory async {
    final directory = await getApplicationDocumentsDirectory();

    final root = Directory('${directory.path}/MyNotes');

    if (!await root.exists()) {
      await root.create(recursive: true);
    }

    return root;
  }

  Future<Directory> getFolderDirectory(String folder) async {
    final root = await notesDirectory;

    final directory = Directory('${root.path}/$folder');

    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    return directory;
  }

  Future<void> initialize() async {
    await getFolderDirectory(defaultFolder);
  }

  Future<List<String>> getFolders() async {
    final root = await notesDirectory;

    final entities = root.listSync(followLinks: false);

    final folders = entities
        .whereType<Directory>()
        .map((directory) => directory.path.split('/').last)
        .toList();

    folders.sort();

    return folders;
  }

  Future<void> createFolder(String name) async {
    final cleaned = name.trim();

    if (cleaned.isEmpty ||
        cleaned.contains('/') ||
        cleaned.contains('\\') ||
        cleaned == '.' ||
        cleaned == '..') {
      throw Exception('Invalid folder name');
    }

    final directory = await getFolderDirectory(cleaned);

    if (directory.existsSync() && directory.listSync().isNotEmpty) {
      // Existing folders are allowed.
      return;
    }

    await directory.create(recursive: true);
  }

  Future<void> saveNote(Note note) async {
    final directory = await getFolderDirectory(note.folder);

    final file = File('${directory.path}/${note.id}.json');

    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(note.toJson()),
      flush: true,
    );
  }

  Future<List<Note>> getNotes({String? folder}) async {
    final root = await notesDirectory;

    final directories = folder == null
        ? root.listSync().whereType<Directory>()
        : [await getFolderDirectory(folder)];

    final List<Note> notes = [];

    for (final directory in directories) {
      await for (final entity in directory.list()) {
        if (entity is! File || !entity.path.endsWith('.json')) {
          continue;
        }

        try {
          final data = jsonDecode(await entity.readAsString());

          notes.add(Note.fromJson(data));
        } catch (e) {
          debugPrint('Could not read ${entity.path}: $e');
        }
      }
    }

    notes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    return notes;
  }

  Future<void> deleteNote(Note note) async {
    final directory = await getFolderDirectory(note.folder);

    final file = File('${directory.path}/${note.id}.json');

    if (await file.exists()) {
      await file.delete();
    }
  }

  Future<void> deleteFolder(String folder) async {
    if (folder == defaultFolder) {
      throw Exception('Cannot delete the default folder');
    }

    final directory = await getFolderDirectory(folder);

    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
  }
}

// --------------------------------------------------
// APPLICATION
// --------------------------------------------------

class MyNotesApp extends StatefulWidget {
  const MyNotesApp({super.key});

  @override
  State<MyNotesApp> createState() => MyNotesAppState();
}

class MyNotesAppState extends State<MyNotesApp> {
  bool isDarkMode = false;

  final StorageService storage = StorageService();

  @override
  void initState() {
    super.initState();
    initializeApp();
  }

  Future<void> initializeApp() async {
    final preferences = await SharedPreferences.getInstance();

    await storage.initialize();

    if (!mounted) return;

    setState(() {
      isDarkMode = preferences.getBool('darkMode') ?? false;
    });
  }

  Future<void> toggleTheme(bool value) async {
    final preferences = await SharedPreferences.getInstance();

    await preferences.setBool('darkMode', value);

    if (!mounted) return;

    setState(() {
      isDarkMode = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'My Notes',

      // Flutter Quill localization
      localizationsDelegates: FlutterQuillLocalizations.localizationsDelegates,
      supportedLocales: FlutterQuillLocalizations.supportedLocales,

      // Light theme
      theme: ThemeData(
        colorSchemeSeed: Colors.deepPurple,
        brightness: Brightness.light,
        useMaterial3: true,
      ),

      // Dark theme
      darkTheme: ThemeData(
        colorSchemeSeed: Colors.deepPurple,
        brightness: Brightness.dark,
        useMaterial3: true,
      ),

      // Existing dark/light mode setting
      themeMode: isDarkMode ? ThemeMode.dark : ThemeMode.light,

      // Existing home screen with all required arguments
      home: HomeScreen(
        storage: storage,
        isDarkMode: isDarkMode,
        onThemeChanged: toggleTheme,
      ),
    );
  }
}

// --------------------------------------------------
// HOME SCREEN
// --------------------------------------------------

class HomeScreen extends StatefulWidget {
  final StorageService storage;
  final bool isDarkMode;
  final ValueChanged<bool> onThemeChanged;

  const HomeScreen({
    super.key,
    required this.storage,
    required this.isDarkMode,
    required this.onThemeChanged,
  });

  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> {
  List<Note> notes = [];
  List<String> folders = [];

  bool loading = true;
  String searchQuery = '';

  @override
  void initState() {
    super.initState();
    refreshData();
  }

  Future<void> refreshData() async {
    setState(() => loading = true);

    await widget.storage.initialize();

    final loadedNotes = await widget.storage.getNotes();
    final loadedFolders = await widget.storage.getFolders();

    if (!mounted) return;

    setState(() {
      notes = loadedNotes;
      folders = loadedFolders;
      loading = false;
    });
  }

  List<Note> get filteredNotes {
    if (searchQuery.isEmpty) return notes;

    return notes.where((note) {
      return note.title.toLowerCase().contains(searchQuery.toLowerCase());
    }).toList();
  }

  Future<void> createNote({String folder = 'General'}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EditorScreen(storage: widget.storage, folder: folder),
      ),
    );

    refreshData();
  }

  Future<void> editNote(Note note) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            EditorScreen(storage: widget.storage, existingNote: note),
      ),
    );

    refreshData();
  }

  Future<void> createFolderDialog() async {
    final controller = TextEditingController();

    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Create folder'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'Enter folder name'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(dialogContext, controller.text);
              },
              child: const Text('Create'),
            ),
          ],
        );
      },
    );

    controller.dispose();

    if (name == null || name.trim().isEmpty) return;

    try {
      await widget.storage.createFolder(name);

      await refreshData();

      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Folder created')));
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Error: $e')));
    }
  }

  Future<void> deleteNoteDialog(Note note) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Delete note?'),
          content: Text('Delete "${note.title}"?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await widget.storage.deleteNote(note);
      await refreshData();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'My Notes',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            tooltip: 'Create folder',
            onPressed: createFolderDialog,
            icon: const Icon(Icons.create_new_folder_outlined),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SettingsScreen(
                    isDarkMode: widget.isDarkMode,
                    onThemeChanged: widget.onThemeChanged,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),

      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => createNote(),
        icon: const Icon(Icons.add),
        label: const Text('Create Note'),
      ),

      body: loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: refreshData,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TextField(
                    decoration: InputDecoration(
                      hintText: 'Search notes...',
                      prefixIcon: const Icon(Icons.search),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    onChanged: (value) {
                      setState(() => searchQuery = value);
                    },
                  ),

                  const SizedBox(height: 24),

                  Text(
                    'My Folders',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),

                  const SizedBox(height: 12),

                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: folders.map((folder) {
                      return ActionChip(
                        avatar: const Icon(Icons.folder_outlined),
                        label: Text(folder),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => FolderScreen(
                                storage: widget.storage,
                                folder: folder,
                              ),
                            ),
                          ).then((_) => refreshData());
                        },
                      );
                    }).toList(),
                  ),

                  const SizedBox(height: 28),

                  Text(
                    'Recent Notes',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),

                  const SizedBox(height: 12),

                  if (filteredNotes.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 45),
                      child: Column(
                        children: [
                          Icon(
                            Icons.note_alt_outlined,
                            size: 60,
                            color: colorScheme.outline,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No notes found',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 6),
                          const Text('Create your first note.'),
                        ],
                      ),
                    ),

                  ...filteredNotes.map((note) {
                    return Card(
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.description_outlined),
                        ),
                        title: Text(
                          note.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${note.folder} • ${note.updatedAt.toLocal()}'
                              .split('.')
                              .first,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => editNote(note),
                        trailing: PopupMenuButton<String>(
                          onSelected: (value) {
                            if (value == 'delete') {
                              deleteNoteDialog(note);
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('Delete'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
    );
  }
}

// --------------------------------------------------
// FOLDER SCREEN
// --------------------------------------------------

class FolderScreen extends StatefulWidget {
  final StorageService storage;
  final String folder;

  const FolderScreen({super.key, required this.storage, required this.folder});

  @override
  State<FolderScreen> createState() => FolderScreenState();
}

class FolderScreenState extends State<FolderScreen> {
  List<Note> notes = [];
  bool loading = true;

  @override
  void initState() {
    super.initState();
    loadNotes();
  }

  Future<void> loadNotes() async {
    final result = await widget.storage.getNotes(folder: widget.folder);

    if (!mounted) return;

    setState(() {
      notes = result;
      loading = false;
    });
  }

  Future<void> createNote() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            EditorScreen(storage: widget.storage, folder: widget.folder),
      ),
    );

    loadNotes();
  }

  Future<void> editNote(Note note) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            EditorScreen(storage: widget.storage, existingNote: note),
      ),
    );

    loadNotes();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.folder)),
      floatingActionButton: FloatingActionButton(
        onPressed: createNote,
        child: const Icon(Icons.add),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : notes.isEmpty
          ? const Center(child: Text('This folder is empty'))
          : ListView.builder(
              itemCount: notes.length,
              itemBuilder: (context, index) {
                final note = notes[index];

                return ListTile(
                  leading: const Icon(Icons.note_outlined),
                  title: Text(note.title),
                  subtitle: Text(note.updatedAt.toLocal().toString()),
                  onTap: () => editNote(note),
                );
              },
            ),
    );
  }
}

// --------------------------------------------------
// FULL SCREEN RICH TEXT EDITOR
// --------------------------------------------------

class EditorScreen extends StatefulWidget {
  final StorageService storage;
  final String folder;
  final Note? existingNote;

  const EditorScreen({
    super.key,
    required this.storage,
    this.folder = 'General',
    this.existingNote,
  });

  @override
  State<EditorScreen> createState() => EditorScreenState();
}

class EditorScreenState extends State<EditorScreen> {
  late QuillController quillController;

  final TextEditingController titleController = TextEditingController();

  final FocusNode editorFocusNode = FocusNode();

  final ScrollController editorScrollController = ScrollController();

  bool saving = false;

  late String noteId;
  late String folder;

  @override
  void initState() {
    super.initState();

    final note = widget.existingNote;

    noteId = note?.id ?? const Uuid().v4();
    folder = note?.folder ?? widget.folder;

    titleController.text = note?.title ?? '';

    final document = note == null
        ? Document()
        : Document.fromJson(note.content);

    quillController = QuillController(
      document: document,
      selection: const TextSelection.collapsed(offset: 0),
    );
  }

  Future<void> saveNote() async {
    if (saving) return;

    setState(() => saving = true);

    try {
      final title = titleController.text.trim().isEmpty
          ? 'Untitled Note'
          : titleController.text.trim();

      final note = Note(
        id: noteId,
        title: title,
        folder: folder,
        content: quillController.document.toDelta().toJson(),
        updatedAt: DateTime.now(),
      );

      await widget.storage.saveNote(note);

      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Note saved successfully')));

      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Unable to save note: $e')));

      setState(() => saving = false);
    }
  }

  @override
  void dispose() {
    titleController.dispose();
    quillController.dispose();
    editorFocusNode.dispose();
    editorScrollController.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) saveNote();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: saveNote,
          ),
          title: Text(folder),
          actions: [
            IconButton(
              tooltip: 'Save',
              onPressed: saving ? null : saveNote,
              icon: saving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
            ),
          ],
        ),

        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: TextField(
                controller: titleController,
                style: Theme.of(context).textTheme.headlineSmall,
                decoration: const InputDecoration(
                  hintText: 'Note title',
                  border: InputBorder.none,
                ),
              ),
            ),

            const Divider(height: 1),

            // Rich-text formatting toolbar
            QuillSimpleToolbar(
              controller: quillController,
              config: const QuillSimpleToolbarConfig(),
            ),

            const Divider(height: 1),

            // Full-screen editing area
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: QuillEditor.basic(
                  controller: quillController,
                  focusNode: editorFocusNode,
                  scrollController: editorScrollController,
                  config: const QuillEditorConfig(
                    placeholder: 'Start writing your note...',
                    expands: true,
                    padding: EdgeInsets.zero,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------
// SETTINGS SCREEN
// --------------------------------------------------

class SettingsScreen extends StatelessWidget {
  final bool isDarkMode;
  final ValueChanged<bool> onThemeChanged;

  const SettingsScreen({
    super.key,
    required this.isDarkMode,
    required this.onThemeChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          SwitchListTile(
            secondary: Icon(isDarkMode ? Icons.dark_mode : Icons.light_mode),
            title: const Text('Dark Mode'),
            subtitle: const Text('Switch between dark and light themes'),
            value: isDarkMode,
            onChanged: onThemeChanged,
          ),

          const Divider(),

          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Application'),
            subtitle: Text('My Notes Version 1.0'),
          ),

          const ListTile(
            leading: Icon(Icons.storage_outlined),
            title: Text('Storage'),
            subtitle: Text('Application Documents/MyNotes'),
          ),
        ],
      ),
    );
  }
}
