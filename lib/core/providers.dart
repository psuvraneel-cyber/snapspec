import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database/document_repository.dart';
import 'database/vault_store.dart';

final documentRepositoryProvider = Provider<DocumentRepository>((ref) {
  final repo = DocumentRepository(store: FileVaultStore());
  ref.onDispose(repo.dispose);
  return repo;
});

enum UserGoal { unset, exams, govtId, tools }

final highContrastProvider = StateProvider<bool>((ref) {
  return false;
});

final themeModeProvider = StateProvider<ThemeMode>((ref) {
  return ThemeMode.system;
});

final userGoalProvider = StateProvider<UserGoal>((ref) => UserGoal.unset);

/// True once the user selects or dismisses the first-run goal picker.
/// Defaults to true until [DocumentShrinkingApp] restores real device settings.
final onboardingDoneProvider = StateProvider<bool>((ref) => true);

final ratingPromptDoneProvider = StateProvider<bool>((ref) => false);

final appLocaleCodeProvider = StateProvider<String>((ref) => 'en');

final dismissedUpdateVersionProvider = StateProvider<int?>((ref) => null);
