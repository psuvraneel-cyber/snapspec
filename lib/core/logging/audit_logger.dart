import 'package:uuid/uuid.dart';
import '../../models/document_models.dart';
import '../database/document_repository.dart';

class AuditLogger {
  static const _uuid = Uuid();
  final DocumentRepository repository;
  final String sessionId;

  const AuditLogger({
    required this.repository,
    required this.sessionId,
  });

  void logEvent({
    required String eventType,
    required String stageName,
    String? presetId,
    int? inputSizeBytes,
    int? outputSizeBytes,
    int? latencyMs,
    String? errorCode,
  }) {
    repository.recordAudit(
      AuditLog(
        logId: _uuid.v4(),
        sessionId: sessionId,
        eventType: eventType,
        stageName: stageName,
        presetId: presetId,
        inputSizeBytes: inputSizeBytes,
        outputSizeBytes: outputSizeBytes,
        latencyMs: latencyMs,
        errorCode: errorCode,
        createdAt: DateTime.now(),
      ),
    );
  }
}
