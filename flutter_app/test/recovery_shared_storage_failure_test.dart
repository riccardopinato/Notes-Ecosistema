import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notes_ecosistema/src/domain/attachments.dart';
import 'package:notes_ecosistema/src/domain/backup.dart';
import 'package:notes_ecosistema/src/domain/disaster_recovery.dart';
import 'package:notes_ecosistema/src/domain/note.dart';
import 'package:notes_ecosistema/src/domain/recovery_journal.dart';
import 'package:notes_ecosistema/src/domain/shared_spaces.dart';
import 'package:notes_ecosistema/src/state/shared_spaces_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fixture {
  _Fixture(this.id)
      : contents = Uint8List.fromList(utf8.encode('synthetic $id attachment')),
        identity = SharedIdentity(id: '$id-owner', displayName: 'Owner $id');

  final String id;
  final Uint8List contents;
  final SharedIdentity identity;

  String get key => Attachments.key(contents, AttachmentType.text);

  late final SharedSpacesSnapshot shared = () {
    final created = SharedSpace(
      id: '$id-space',
      name: 'Synthetic $id space',
      description: '',
      ownerId: identity.id,
      createdAt: 10,
      nameUpdatedAt: 10,
      descriptionUpdatedAt: 10,
      members: [
        SharedMember(
          id: identity.id,
          displayName: identity.displayName,
          role: SharedRole.owner,
          updatedAt: 10,
        ),
      ],
      contentAddedAt: const {},
      contentRemovedAt: const {},
    );
    final invitation = SharedSpaces.invite(
      created,
      identity,
      role: SharedRole.editor,
      now: 20,
    );
    final member = SharedIdentity(id: '$id-editor', displayName: 'Editor $id');
    final joined = SharedSpaces.joinInvite(
      invitation,
      member,
      existing: created,
      now: 30,
    );
    return SharedSpacesSnapshot(
      identity: identity,
      spaces: [joined],
      inviteHistory: [
        SharedInviteRecord(
          id: '$id-invite',
          spaceId: joined.id,
          spaceName: joined.name,
          role: invitation.role,
          code: invitation.encode(),
          issuedAt: invitation.issuedAt,
          expiresAt: invitation.expiresAt,
        ),
      ],
    );
  }();

  late final Uint8List archive = DisasterRecoveryBundle.encodeLoaded(
    snapshot: BackupSnapshot(
      notes: [
        Note(
          id: '$id-note',
          title: 'Synthetic $id',
          body: Attachments.append('Synthetic content', key, 'fixture.txt'),
          favorite: false,
          createdAt: 1,
          updatedAt: 2,
          pinned: false,
          archived: false,
          tags: const [],
          deletedAt: id == 'original' ? 3 : null,
        ),
      ],
      collections: const [],
      drafts: const [],
    ),
    revisions: const [],
    blocks: const [],
    properties: const {'version': 1, 'definitions': [], 'values': []},
    knowledge: const {
      'version': 1,
      'sources': [],
      'relations': [],
      'syncedBlocks': [],
    },
    derivatives: const {'version': 1, 'derivatives': []},
    projects: const {'version': 1, 'projects': [], 'links': []},
    study: const {'version': 1, 'items': [], 'logs': []},
    documents: const {'version': 1, 'annotations': []},
    importProvenance: const {'version': 1, 'records': [], 'batches': []},
    sharedSpaces: shared,
    assets: {key: contents},
    createdAt: 1234,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const prefsChannel = MethodChannel('plugins.flutter.io/shared_preferences');
  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  const prefsKey = 'flutter.shared_spaces_v1';
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late Directory home;
  late File platformPrefs;
  late File noteStageFile;
  late AttachmentStore assets;
  late SharedSpacesController controller;
  late _Fixture original;
  late _Fixture candidate;
  late int rejectWrites;
  late int writeAttempts;
  late bool throwWrite;
  late bool acknowledgeWithoutWriting;
  Completer<void>? writeEntered;
  Completer<void>? permitWrite;

  RecoveryJournal openJournal() => RecoveryJournal(
        Directory('${home.path}/restore_journal'),
        // Tests drive actual files, not Android's native fsync/power loss.
        syncDirectory: (_) async {},
      );

  Future<void> applyArchive(Uint8List bytes) async {
    final data = DisasterRecoveryBundle.decode(bytes);
    // Use real CAS, safety ZIP, Shared Spaces and journal. The notes file is
    // only a host witness of the earlier stage, not a SQLite or Android test.
    await RecoveryWriteSequence.run({
      for (final stage in RecoveryWriteSequence.stages) stage: () async {},
      'assets': () async {
        for (final entry in data.assets.entries) {
          await assets.put(entry.key, entry.value);
        }
      },
      'notes': () async {
        await noteStageFile.writeAsString(
          BackupCodec.encode(data.snapshot),
          flush: true,
        );
      },
      'shared': () => controller.restoreExact(data.sharedSpaces),
    });
  }

  Future<void> checkState(_Fixture expected) async {
    final notes = BackupCodec.decode(await noteStageFile.readAsString());
    expect(notes.notes.single.id, '${expected.id}-note');
    expect(notes.notes.single.deletedAt, expected.id == 'original' ? 3 : null);
    expect(Attachments.refs(notes.notes.single.body).single.key, expected.key);
    expect(await assets.read(expected.key), orderedEquals(expected.contents));
    final raw = await platformPrefs.readAsString();
    expect(raw, SharedSpacesCodec.encode(expected.shared));
    expect(SharedSpacesCodec.encode(controller.snapshot()), raw);
    expect(
      controller.snapshot().spaces.single.roleFor('${expected.id}-editor'),
      SharedRole.editor,
    );
    expect(
      controller.snapshot().inviteHistory.single.id,
      '${expected.id}-invite',
    );
  }

  setUp(() async {
    SharedPreferences.resetStatic();
    rejectWrites = 0;
    writeAttempts = 0;
    throwWrite = false;
    acknowledgeWithoutWriting = false;
    writeEntered = null;
    permitWrite = null;
    home = await Directory.systemTemp.createTemp('notes_synthetic_shared_');
    platformPrefs = File('${home.path}/platform-shared-spaces.json');
    noteStageFile = File('${home.path}/synthetic-note-stage.json');
    original = _Fixture('original');
    candidate = _Fixture('candidate');
    await platformPrefs.writeAsString(
      SharedSpacesCodec.encode(original.shared),
    );
    messenger.setMockMethodCallHandler(pathChannel, (call) async {
      expect(call.method, 'getApplicationSupportDirectory');
      return home.path;
    });
    messenger.setMockMethodCallHandler(prefsChannel, (call) async {
      if (call.method == 'getAll') {
        return <String, Object>{prefsKey: await platformPrefs.readAsString()};
      }
      expect(call.method, 'setString');
      expect(call.arguments['key'], prefsKey);
      writeAttempts++;
      if (throwWrite) {
        throw PlatformException(code: 'SYNTHETIC_IO_FAILURE');
      }
      if (writeEntered?.isCompleted == false) {
        writeEntered!.complete();
        await permitWrite?.future;
      }
      if (rejectWrites > 0) {
        rejectWrites--;
        return false;
      }
      if (!acknowledgeWithoutWriting) {
        await platformPrefs.writeAsString(
          call.arguments['value'] as String,
          flush: true,
        );
      }
      return true;
    });
    assets = await AttachmentStore.open();
    controller = SharedSpacesController();
    await applyArchive(original.archive);
    await checkState(original);
    writeAttempts = 0;
  });

  tearDown(() async {
    controller.dispose();
    messenger.setMockMethodCallHandler(prefsChannel, null);
    messenger.setMockMethodCallHandler(pathChannel, null);
    SharedPreferences.resetStatic();
    await home.delete(recursive: true);
  });

  test(
    'a rejected Shared Spaces write reloads the actual values, not the failed cache',
    () async {
      rejectWrites = 1;
      await expectLater(
        controller.restoreExact(candidate.shared),
        throwsA(isA<StateError>()),
      );
      // The Dart setter updated the cache before the failed platform write.
      // A raw read from the cache must now agree with the backend again.
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getString('shared_spaces_v1'),
        SharedSpacesCodec.encode(original.shared),
      );
      await checkState(original);
      expect(writeAttempts, 1);
    },
  );

  test(
    'a platform exception propagates without publishing the candidate',
    () async {
      throwWrite = true;
      await expectLater(
        controller.restoreExact(candidate.shared),
        throwsA(
          isA<PlatformException>().having(
            (exception) => exception.code,
            'code',
            'SYNTHETIC_IO_FAILURE',
          ),
        ),
      );
      await checkState(original);
      expect(writeAttempts, 1);
    },
  );

  test(
    'candidate is not visible while the platform write is in flight',
    () async {
      writeEntered = Completer<void>();
      permitWrite = Completer<void>();
      final restoring = controller.restoreExact(candidate.shared);
      await writeEntered!.future;
      try {
        await checkState(original);
      } finally {
        permitWrite!.complete();
        await restoring;
        writeEntered = null;
        permitWrite = null;
      }
      final expected = SharedSpacesCodec.encode(candidate.shared);
      expect(await platformPrefs.readAsString(), expected);
      expect(SharedSpacesCodec.encode(controller.snapshot()), expected);
    },
  );

  test(
    'candidate write rejected: journal rolls back and preserves old assets',
    () async {
      rejectWrites = 1;
      final journal = openJournal();
      await expectLater(
        RecoveryTransaction.run(
          journal: journal,
          originalSnapshot: original.archive,
          applyCandidate: () => applyArchive(candidate.archive),
          applyOriginal: applyArchive,
        ),
        throwsA(isA<StateError>()),
      );
      expect(writeAttempts, 2);
      expect(await journal.hasPending, isFalse);
      await checkState(original);
      expect(
        await assets.read(candidate.key),
        orderedEquals(candidate.contents),
      );
    },
  );

  test(
    'failed rollback remains pending; reopening restores exact state once',
    () async {
      rejectWrites = 2;
      final journal = openJournal();
      await expectLater(
        RecoveryTransaction.run(
          journal: journal,
          originalSnapshot: original.archive,
          applyCandidate: () => applyArchive(candidate.archive),
          applyOriginal: applyArchive,
        ),
        throwsA(isA<StateError>()),
      );
      expect(writeAttempts, 2);
      expect(await journal.hasPending, isTrue);
      expect(await journal.readPending(), orderedEquals(original.archive));

      controller.dispose();
      SharedPreferences.resetStatic();
      controller = SharedSpacesController();
      assets = await AttachmentStore.open();
      expect(
        await RecoveryTransaction.recoverPending(
          journal: openJournal(),
          applyOriginal: applyArchive,
        ),
        isTrue,
      );
      await checkState(original);
      expect(
        await assets.read(candidate.key),
        orderedEquals(candidate.contents),
      );
      expect(
        await RecoveryTransaction.recoverPending(
          journal: openJournal(),
          applyOriginal: (_) async => fail('Completed journal must not replay'),
        ),
        isFalse,
      );
      expect(writeAttempts, 3);

      await RecoveryTransaction.run(
        journal: openJournal(),
        originalSnapshot: original.archive,
        applyCandidate: () => applyArchive(candidate.archive),
        applyOriginal: applyArchive,
      );
      await checkState(candidate);
      expect(await assets.read(original.key), orderedEquals(original.contents));
      expect(writeAttempts, 4);
    },
  );

  test('positive acknowledgement without matching readback fails closed',
      () async {
    acknowledgeWithoutWriting = true;
    await expectLater(
      controller.restoreExact(candidate.shared),
      throwsA(isA<StateError>()),
    );
    expect(writeAttempts, 1);
    expect(
        (await SharedPreferences.getInstance()).getString('shared_spaces_v1'),
        SharedSpacesCodec.encode(original.shared));
    await checkState(original);
  });

  test(
      'concurrent edit waits for exact restore and applies to restored identity',
      () async {
    writeEntered = Completer<void>();
    permitWrite = Completer<void>();
    final restoring = controller.restoreExact(candidate.shared);
    await writeEntered!.future;
    final editing = controller.setIdentityName('After restore');
    try {
      await Future<void>.delayed(Duration.zero);
      expect(writeAttempts, 1,
          reason: 'second write must not enter the platform');
      expect(controller.snapshot().identity.id, original.shared.identity.id);
    } finally {
      permitWrite!.complete();
      await Future.wait([restoring, editing]);
    }
    final persisted =
        SharedSpacesCodec.decode(await platformPrefs.readAsString());
    expect(persisted.identity.id, candidate.shared.identity.id);
    expect(persisted.identity.displayName, 'After restore');
    expect(persisted.inviteHistory.single.id,
        candidate.shared.inviteHistory.single.id);
    expect(
        persisted.spaces.single.roleFor('candidate-editor'), SharedRole.editor);
    expect(SharedSpacesCodec.encode(controller.snapshot()),
        SharedSpacesCodec.encode(persisted));
  });

  test('Shared Live Sync preserves persisted invitation history after restart',
      () async {
    final before = controller.snapshot();
    final changedSpace = before.spaces.single.copyWith(
      description: 'Synthetic incoming description',
      descriptionUpdatedAt: 50,
    );
    await controller.applyLiveSync([changedSpace]);
    expect(controller.snapshot().inviteHistory.single.id,
        before.inviteHistory.single.id);
    // Reopen from the platform; do not rely on controller memory or Dart cache.
    controller.dispose();
    SharedPreferences.resetStatic();
    controller = SharedSpacesController();
    await controller.load();
    final reopened = controller.snapshot();
    expect(
        reopened.spaces.single.description, 'Synthetic incoming description');
    expect(reopened.inviteHistory.single.id, before.inviteHistory.single.id);
    expect(
        reopened.inviteHistory.single.code, before.inviteHistory.single.code);
    expect(
        reopened.spaces.single.roleFor('original-editor'), SharedRole.editor);
  });
}
