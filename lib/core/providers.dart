import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database/document_repository.dart';
import 'database/vault_store.dart';

final documentRepositoryProvider = Provider<DocumentRepository>((ref) {
  final repo = DocumentRepository(store: FileVaultStore());
  ref.onDispose(repo.dispose);
  return repo;
});

final highContrastProvider = StateProvider<bool>((ref) {
  return false;
});

final themeModeProvider = StateProvider<ThemeMode>((ref) {
  return ThemeMode.system;
});
