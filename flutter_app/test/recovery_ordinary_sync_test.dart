import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notes_ecosistema/src/data/legacy_notes_database.dart';
import 'package:notes_ecosistema/src/domain/attachments.dart';
import 'package:notes_ecosistema/src/domain/recovery_journal.dart';
import 'package:notes_ecosistema/src/domain/sync.dart';
import 'package:notes_ecosistema/src/sync/github_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SyntheticDatabase extends LegacyNotesDatabase {
  final rows = <String, SyncDocument>{};
  int syncWrites = 0;
  Completer<void>? writeEntered;
  Future<void>? resumeWrite;

  @override
  Future<Set<String>> syncDocumentIds() async => rows.keys.toSet();

  @override
  Future<SyncDocument?> syncDocument(String id) async => rows[id];

  @override
  Future<void> applySyncDocument(SyncDocument document) async {
    syncWrites++;
    writeEntered?.complete();
    await resumeWrite;
    rows[document.id] = document;
  }
}

class _SyntheticApi implements GitHubApi {
  _SyntheticApi(this.config, this.document, this.bytes,
      {this.assetRead, this.resume});

  @override
  final GitHubConfig config;
  final SyncDocument document;
  final Uint8List bytes;
  final Completer<void>? assetRead;
  final Future<void>? resume;
  int calls = 0;
  bool closed = false;

  @override
  Future<bool> verify({bool checkHead = true}) async {
    calls++;
    return true;
  }

  @override
  Future<String> head() async => 'synthetic-head';

  @override
  Future<List<RemoteFile>> listNotes(String ref) async =>
      [RemoteFile(SyncCodec.filename(document.id), 'synthetic-sha')];

  @override
  Future<SyncDocument> readNote(RemoteFile file, String ref) async => document;

  @override
  Future<Uint8List> downloadAsset(String key, String ref) async {
    Attachments.verify(key, bytes);
    assetRead?.complete();
    await resume;
    return bytes;
  }

  @override
  void close() => closed = true;

  // Fail loudly if production attempts any other I/O in this test.
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const path = MethodChannel('plugins.flutter.io/path_provider');
  const secure = MethodChannel('notes.ecosystem/secure');
  const config = GitHubConfig(
    owner: 'synthetic',
    repo: 'fixture',
    branch: 'main',
    folder: 'notes',
    token: 'fixture-not-a-token',
  );
  final data = Uint8List.fromList(utf8.encode('synthetic remote CAS bytes'));
  final key = Attachments.key(data, AttachmentType.text);
  final note = SyncDocument(
    id: 'synthetic-note',
    title: 'Synthetic tombstone',
    body: Attachments.append('Synthetic note', key, 'test.txt'),
    favorite: false,
    createdAt: 1,
    updatedAt: 2,
    deletedAt: 2,
    archived: false,
    pinned: false,
    tags: const ['synthetic'],
  );
  late Directory home;
  late _SyntheticDatabase database;
  late Object pauseOwner;

  setUp(() async {
    home = await Directory.systemTemp.createTemp('notes_synthetic_ordinary_');
    database = _SyntheticDatabase();
    pauseOwner = Object();
    SharedPreferences.setMockInitialValues({
      'github_owner': config.owner,
      'github_repo': config.repo,
      'github_branch': config.branch,
      'github_folder': config.folder,
    });
    messenger.setMockMethodCallHandler(path, (call) async {
      expect(call.method, 'getApplicationSupportDirectory');
      return home.path;
    });
    messenger.setMockMethodCallHandler(secure, (call) async {
      expect(call.method, 'readGitHubToken');
      return config.token;
    });
  });

  tearDown(() async {
    GitHubSyncService.endRestorePause(pauseOwner);
    messenger.setMockMethodCallHandler(path, null);
    messenger.setMockMethodCallHandler(secure, null);
    await home.delete(recursive: true);
  });

  test('already started ordinary download finishes before snapshot can enter',
      () async {
    final entered = Completer<void>();
    final resume = Completer<void>();
    final api = _SyntheticApi(config, note, data,
        assetRead: entered, resume: resume.future);
    final running = GitHubSyncService(database, createApi: (_) => api).run();
    await entered.future;
    try {
      final enteredRestore = GitHubSyncService.tryBeginRestorePause(pauseOwner);
      if (enteredRestore) {
        final snapshotIds = database.rows.keys.toList();
        resume.complete();
        await running;
        expect(database.rows.keys, snapshotIds,
            reason:
                'In-flight sync changed note IDs between snapshot and restore');
        fail('An active sync must refuse restore admission');
      }
      expect(database.rows, isEmpty);
      final separate =
          GitHubSyncService(database, createApi: (_) => fail('parallel I/O'));
      await expectLater(separate.run(), throwsFormatException);
    } finally {
      if (!resume.isCompleted) resume.complete();
      await running;
    }
    expect(api.closed, isTrue);
    expect(database.syncWrites, 1);
    expect(GitHubSyncService.tryBeginRestorePause(pauseOwner), isTrue);
    expect(database.rows.keys, [note.id]);
    expect(database.rows[note.id]!.deletedAt, 2);
    expect(await (await AttachmentStore.open()).read(key), orderedEquals(data));
  });

  test('snapshot, apply, failed undo and new shell all exclude ordinary writes',
      () async {
    final operations = RecoveryExecutionGate();
    pauseOwner = operations.syncPauseOwner;
    final firstShell = Object();
    final replacementShell = Object();
    expect(operations.tryBegin(firstShell), isTrue);
    expect(GitHubSyncService.tryBeginRestorePause(pauseOwner), isTrue);
    final journalDir = Directory('${home.path}/restore_journal');
    RecoveryJournal journal() =>
        RecoveryJournal(journalDir, syncDirectory: (_) async {});
    final original =
        Uint8List.fromList(utf8.encode('synthetic exact undo snapshot'));
    int apiStarts = 0;
    final ordinary = GitHubSyncService(database, createApi: (_) {
      apiStarts++;
      return _SyntheticApi(config, note, data);
    });
    Future<void> blocked() =>
        expectLater(ordinary.run(), throwsFormatException);

    await blocked(); // safety snapshot (before journal.begin)
    await expectLater(ordinary.connect(config), throwsFormatException);
    await expectLater(ordinary.disconnect(), throwsFormatException);
    await expectLater(
        ordinary.resolve(note.id, 'remote'), throwsFormatException);
    await expectLater(
      RecoveryTransaction.run(
        journal: journal(),
        originalSnapshot: original,
        applyCandidate: () async {
          await blocked();
          expect(await journal().hasUnsettled, isTrue);
          throw StateError('synthetic candidate failure');
        },
        applyOriginal: (bytes) async {
          expect(bytes, orderedEquals(original));
          await blocked();
          throw StateError('synthetic undo failure');
        },
      ),
      throwsStateError,
    );
    final pending = journal();
    expect(await pending.hasUnsettled, isTrue);
    expect(await pending.readPending(), orderedEquals(original));
    expect(apiStarts, 0);

    expect(operations.tryBegin(replacementShell), isFalse);
    operations.end(replacementShell); // a stale/other shell cannot release it
    expect(operations.tryBegin(replacementShell), isFalse);
    operations.end(firstShell);
    await operations.idle;
    expect(operations.tryBegin(replacementShell), isTrue);
    expect(identical(operations.syncPauseOwner, pauseOwner), isTrue);
    GitHubSyncService.endRestorePause(replacementShell); // not the stable owner
    await blocked();
    var replays = 0;
    expect(
        await RecoveryTransaction.recoverPending(
          journal: pending,
          applyOriginal: (bytes) async {
            expect(bytes, orderedEquals(original));
            await blocked();
            replays++;
          },
        ),
        isTrue);
    expect(await pending.hasUnsettled, isFalse);
    expect(
        await RecoveryTransaction.recoverPending(
          journal: journal(),
          applyOriginal: (_) async => fail('must not replay'),
        ),
        isFalse);
    expect(replays, 1);
    expect(apiStarts, 0);
    GitHubSyncService.endRestorePause(operations.syncPauseOwner);
    operations.end(replacementShell);
    expect((await ordinary.run()).message, 'Sincronizzazione completata');
    expect(apiStarts, 1);
    expect(database.syncWrites, 1);
  });

  test('in-flight resolution keeps one lease through its nested ordinary run',
      () async {
    final directory = Directory('${home.path}/github-sync');
    await directory.create();
    final file = File('${directory.path}/${SyncCodec.hash(config.key)}.json');
    await file.writeAsString(jsonEncode({
      'version': 1,
      'records': {
        note.id: GitHubSyncRecord(
                base: note,
                local: note,
                remote: note,
                conflict: true,
                sha: 'synthetic-sha')
            .toJson(),
      },
    }));
    final entered = Completer<void>();
    final release = Completer<void>();
    database.writeEntered = entered;
    database.resumeWrite = release.future;
    final api = _SyntheticApi(config, note, data);
    final ordinary = GitHubSyncService(database, createApi: (_) => api);
    final resolving = ordinary.resolve(note.id, 'remote');
    await entered.future;
    try {
      expect(GitHubSyncService.tryBeginRestorePause(pauseOwner), isFalse);
    } finally {
      release.complete();
      await resolving;
    }
    expect(api.calls, 1);
    expect(api.closed, isTrue);
    expect(database.rows[note.id], note);
    expect(database.syncWrites, 1);
    expect(GitHubSyncService.tryBeginRestorePause(pauseOwner), isTrue);
  });
}
