import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../domain/shared_spaces.dart';

class SharedSpacesState {
  const SharedSpacesState({
    this.identity,
    this.spaces = const [],
    this.inviteHistory = const [],
    this.loading = true,
    this.error,
  });

  final SharedIdentity? identity;
  final List<SharedSpace> spaces;
  final List<SharedInviteRecord> inviteHistory;
  final bool loading;
  final Object? error;

  SharedSpace? byId(String id) {
    for (final space in spaces) {
      if (space.id == id) return space;
    }
    return null;
  }

  List<SharedInviteRecord> invitesFor(String spaceId) {
    final result = inviteHistory
        .where((invite) => invite.spaceId == spaceId)
        .toList(growable: false)
      ..sort((a, b) => b.issuedAt.compareTo(a.issuedAt));
    return result;
  }

  SharedSpacesState copyWith({
    SharedIdentity? identity,
    List<SharedSpace>? spaces,
    List<SharedInviteRecord>? inviteHistory,
    bool? loading,
    Object? error,
    bool clearError = false,
  }) =>
      SharedSpacesState(
        identity: identity ?? this.identity,
        spaces: spaces ?? this.spaces,
        inviteHistory: inviteHistory ?? this.inviteHistory,
        loading: loading ?? this.loading,
        error: clearError ? null : error ?? this.error,
      );
}

class SharedSpacesController extends StateNotifier<SharedSpacesState> {
  SharedSpacesController() : super(const SharedSpacesState()) {
    unawaited(load());
  }

  static const _key = 'shared_spaces_v1';
  Future<void> _tail = Future<void>.value();
  String? _verifiedRaw;
  bool _needsReconciliation = false;

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final next = _tail.then((_) => operation());
    // The caller still receives the failure; it must not poison the queue.
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }

  Future<void> load() => _serialize(() async {
        state = state.copyWith(loading: true, clearError: true);
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.reload();
          final raw = prefs.getString(_key);
          if (raw == null || raw.trim().isEmpty) {
            await _commit(
              SharedSpacesState(
                identity: SharedSpaces.newIdentity(),
                loading: false,
              ),
              exact: true,
            );
            return;
          }
          final snapshot = SharedSpacesCodec.decode(raw);
          _verifiedRaw = raw;
          _needsReconciliation = false;
          if (mounted) {
            state = SharedSpacesState(
              identity: snapshot.identity,
              spaces: snapshot.spaces,
              inviteHistory: snapshot.inviteHistory,
              loading: false,
            );
          }
        } catch (error) {
          _needsReconciliation = true;
          if (mounted) state = state.copyWith(loading: false, error: error);
        }
      });

  Future<void> _checkReconciliation(SharedPreferences prefs) async {
    if (!_needsReconciliation) return;
    await prefs.reload();
    if (prefs.getString(_key) != _verifiedRaw) {
      throw StateError('Stato degli spazi condivisi da rileggere.');
    }
    _needsReconciliation = false;
  }

  Future<void> _commit(SharedSpacesState candidate,
      {bool exact = false}) async {
    final raw = SharedSpacesCodec.encode(_snapshotOf(candidate));
    final prefs = await SharedPreferences.getInstance();
    // An ordinary edit must not overwrite data after an ambiguous write. An
    // exact journal replay is allowed to put its checked snapshot back.
    if (!exact) await _checkReconciliation(prefs);
    try {
      if (!await prefs.setString(_key, raw)) {
        throw StateError('Impossibile salvare gli spazi condivisi.');
      }
      // A lookup after setString still reads the optimistically updated cache.
      await prefs.reload();
      if (prefs.getString(_key) != raw) {
        throw StateError('Rilettura degli spazi condivisi non verificabile.');
      }
    } catch (error, stack) {
      _needsReconciliation = true;
      try {
        await _checkReconciliation(prefs);
      } catch (_) {
        // If even reload fails or the platform differs, publish nothing and
        // keep ordinary mutations/safety snapshots subject to reconciliation.
      }
      Error.throwWithStackTrace(error, stack);
    }
    _verifiedRaw = raw;
    _needsReconciliation = false;
    if (mounted) state = candidate;
  }

  int _clock(SharedSpace? space) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (space == null) return now;
    return now > space.updatedAt ? now : space.updatedAt + 1;
  }

  SharedIdentity get _identity {
    final value = state.identity;
    if (value == null) {
      throw const FormatException(
        'Profilo collaborazione non ancora disponibile.',
      );
    }
    return value;
  }

  SharedSpace _space(String id) {
    final value = state.byId(id);
    if (value == null) {
      throw const FormatException('Spazio condiviso non trovato.');
    }
    return value;
  }

  Future<void> _replace(SharedSpace next) async {
    final spaces = [
      for (final space in state.spaces)
        if (space.id == next.id) next else space,
    ];
    if (!spaces.any((space) => space.id == next.id)) {
      spaces.add(next);
    }
    spaces.sort(
      (a, b) => b.updatedAt.compareTo(a.updatedAt),
    );
    await _commit(state.copyWith(spaces: spaces, clearError: true));
  }

  SharedSpacesSnapshot snapshot() => _snapshotOf(state);

  SharedSpacesSnapshot _snapshotOf(SharedSpacesState value) {
    final identity = value.identity;
    if (identity == null) {
      throw const FormatException(
        'Profilo collaborazione non ancora disponibile.',
      );
    }
    return SharedSpacesSnapshot(
      identity: identity,
      spaces: List.unmodifiable(value.spaces),
      inviteHistory: List.unmodifiable(value.inviteHistory),
    );
  }

  Future<SharedSpacesSnapshot> snapshotAfterWrites() => _serialize(() async {
        if (state.error != null) {
          throw StateError('Stato degli spazi condivisi non verificato.');
        }
        if (_needsReconciliation) {
          await _checkReconciliation(await SharedPreferences.getInstance());
        }
        return snapshot();
      });

  Future<void> restoreExact(SharedSpacesSnapshot snapshot) =>
      _serialize(() => _commit(
            SharedSpacesState(
              identity: snapshot.identity,
              spaces: List.unmodifiable(snapshot.spaces),
              inviteHistory: List.unmodifiable(snapshot.inviteHistory),
              loading: false,
            ),
            exact: true,
          ));

  Future<void> setIdentityName(String name) => _serialize(() async {
        final current = _identity;
        final next = current.copyWith(displayName: name.trim());
        SharedSpaces.validateIdentity(next);
        final now = DateTime.now().millisecondsSinceEpoch;
        final spaces = state.spaces.map((space) {
          final index =
              space.members.indexWhere((member) => member.id == current.id);
          if (index < 0) return space;
          final members = [...space.members];
          final old = members[index];
          members[index] = old.copyWith(
            displayName: next.displayName,
            updatedAt: now > old.clock ? now : old.clock + 1,
          );
          return space.copyWith(members: members);
        }).toList(growable: false);
        await _commit(state.copyWith(
          identity: next,
          spaces: spaces,
          clearError: true,
        ));
      });

  Future<void> bindGitHubAccount({
    required String userId,
    required String login,
  }) =>
      _serialize(() async {
        final current = _identity;
        final canonicalId = SharedSpaces.githubIdentityId(userId);
        if (current.id == canonicalId &&
            current.githubUserId == userId &&
            current.githubLogin == login) {
          return;
        }
        final snapshot = SharedSpaces.bindGitHubIdentity(
          SharedSpacesSnapshot(
            identity: _identity,
            spaces: state.spaces,
            inviteHistory: state.inviteHistory,
          ),
          userId: userId,
          login: login,
        );
        await _commit(state.copyWith(
          identity: snapshot.identity,
          spaces: snapshot.spaces,
          clearError: true,
        ));
      });

  Future<String> createSpace(
    String name, {
    String description = '',
  }) =>
      _serialize(() async {
        if (state.spaces.length >= SharedSpaces.maxSpaces) {
          throw const FormatException(
            'Puoi creare fino a 30 Shared Spaces.',
          );
        }
        final space = SharedSpaces.create(
          owner: _identity,
          name: name,
          description: description,
        );
        await _commit(state.copyWith(
          spaces: [space, ...state.spaces],
          clearError: true,
        ));
        return space.id;
      });

  Future<void> updateDetails(
    String spaceId, {
    required String name,
    required String description,
  }) =>
      _serialize(() async {
        final current = _space(spaceId);
        final next = SharedSpaces.rename(
          current,
          _identity,
          name: name,
          description: description,
          now: _clock(current),
        );
        await _replace(next);
      });

  Future<void> linkContent(String spaceId, String contentId) =>
      _serialize(() async {
        final current = _space(spaceId);
        final next = SharedSpaces.linkContent(
          current,
          _identity.id,
          contentId,
          now: _clock(current),
        );
        await _replace(next);
      });

  Future<void> unlinkContent(String spaceId, String contentId) =>
      _serialize(() async {
        final current = _space(spaceId);
        final next = SharedSpaces.unlinkContent(
          current,
          _identity.id,
          contentId,
          now: _clock(current),
        );
        await _replace(next);
      });

  Future<void> setMemberRole(
    String spaceId,
    String memberId,
    SharedRole role,
  ) =>
      _serialize(() async {
        final current = _space(spaceId);
        final next = SharedSpaces.updateMember(
          current,
          _identity,
          memberId,
          role: role,
          now: _clock(current),
        );
        await _replace(next);
      });

  Future<void> removeMember(
    String spaceId,
    String memberId,
  ) =>
      _serialize(() async {
        final current = _space(spaceId);
        final next = SharedSpaces.removeMember(
          current,
          _identity,
          memberId,
          now: _clock(current),
        );
        await _replace(next);
      });

  String createInvite(
    String spaceId, {
    SharedRole role = SharedRole.editor,
  }) {
    final current = _space(spaceId);
    return SharedSpaces.invite(
      current,
      _identity,
      role: role,
      now: _clock(current),
    ).encode();
  }

  Future<String> createPersistentInvite(
    String spaceId, {
    SharedRole role = SharedRole.editor,
  }) =>
      _serialize(() async {
        final current = _space(spaceId);
        final at = _clock(current);
        final invite = SharedSpaces.invite(
          current,
          _identity,
          role: role,
          now: at,
        );
        final code = invite.encode();
        final record = SharedInviteRecord(
          id: const Uuid().v4(),
          spaceId: current.id,
          spaceName: current.name,
          role: role,
          code: code,
          issuedAt: invite.issuedAt,
          expiresAt: invite.expiresAt,
        );
        SharedSpaces.validateInviteRecord(record);
        final history = [record, ...state.inviteHistory]
          ..sort((a, b) => b.issuedAt.compareTo(a.issuedAt));
        await _commit(state.copyWith(
          inviteHistory: history.take(SharedSpaces.maxInviteHistory).toList(),
          clearError: true,
        ));
        return code;
      });

  Future<void> clearExpiredInvites({int? now}) => _serialize(() async {
        final clock = now ?? DateTime.now().millisecondsSinceEpoch;
        final next = state.inviteHistory
            .where((invite) => !invite.isExpiredAt(clock))
            .toList(growable: false);
        if (next.length == state.inviteHistory.length) return;
        await _commit(state.copyWith(inviteHistory: next, clearError: true));
      });

  Future<void> addComment(
    String spaceId, {
    required String body,
    String? subjectId,
  }) =>
      _serialize(() async {
        final current = _space(spaceId);
        final next = SharedSpaces.addComment(
          current,
          _identity,
          body: body,
          subjectId: subjectId,
          now: _clock(current),
        );
        await _replace(next);
      });

  Future<void> editComment(
    String spaceId,
    String commentId, {
    required String body,
  }) =>
      _serialize(() async {
        final current = _space(spaceId);
        final next = SharedSpaces.editComment(
          current,
          _identity,
          commentId,
          body: body,
          now: _clock(current),
        );
        await _replace(next);
      });

  Future<void> removeComment(
    String spaceId,
    String commentId,
  ) =>
      _serialize(() async {
        final current = _space(spaceId);
        final next = SharedSpaces.removeComment(
          current,
          _identity,
          commentId,
          now: _clock(current),
        );
        await _replace(next);
      });

  Future<void> leaveSpace(String spaceId) => _serialize(() async {
        final current = _space(spaceId);
        final next = SharedSpaces.leave(
          current,
          _identity,
          now: _clock(current),
        );
        await _replace(next);
      });

  Future<String> joinInvite(String code) => _serialize(() async {
        final invite = SharedSpaceInvite.decode(code);
        final existing = state.byId(invite.spaceId);
        final joined = SharedSpaces.joinInvite(
          invite,
          _identity,
          existing: existing,
          now: _clock(existing),
        );
        await _replace(joined);
        return joined.id;
      });

  Future<void> mergeRemoteSpace(SharedSpace remote) => _serialize(() async {
        SharedSpaces.validateSpace(remote);
        final current = state.byId(remote.id);
        final identity = _identity;

        if (current == null) {
          if (!remote.canRead(identity.id)) {
            throw const FormatException(
              'Importa prima l’invito per accedere a questo spazio.',
            );
          }
          await _replace(remote);
          return;
        }

        if (!current.canRead(identity.id) && !remote.canRead(identity.id)) {
          throw const FormatException(
            'Il tuo profilo non appartiene a questo spazio.',
          );
        }
        final merged = SharedSpaces.merge(current, remote);
        await _replace(merged);
      });

  Future<void> applyLiveSync(List<SharedSpace> spaces) => _serialize(() async {
        if (spaces.length > SharedSpaces.maxSpaces) {
          throw const FormatException('Troppi Shared Spaces sincronizzati.');
        }
        final ids = <String>{};
        for (final space in spaces) {
          SharedSpaces.validateSpace(space);
          if (!ids.add(space.id)) {
            throw const FormatException('Shared Space duplicato nel sync.');
          }
        }
        final ordered = [...spaces]
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        final identity = _identity;
        final currentRaw = SharedSpacesCodec.encode(
          SharedSpacesSnapshot(
            identity: identity,
            spaces: state.spaces,
          ),
        );
        final nextRaw = SharedSpacesCodec.encode(
          SharedSpacesSnapshot(
            identity: identity,
            spaces: ordered,
          ),
        );
        if (currentRaw == nextRaw) return;
        await _commit(state.copyWith(spaces: ordered, clearError: true));
      });

  Future<void> forgetSpace(String spaceId) => _serialize(() async {
        _space(spaceId);
        final spaces =
            state.spaces.where((space) => space.id != spaceId).toList();
        await _commit(state.copyWith(spaces: spaces, clearError: true));
      });
}

final sharedSpacesProvider =
    StateNotifierProvider<SharedSpacesController, SharedSpacesState>(
  (ref) => SharedSpacesController(),
);
