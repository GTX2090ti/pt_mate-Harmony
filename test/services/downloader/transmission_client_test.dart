import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/downloader/downloader_models.dart';
import 'package:pt_mate/services/downloader/transmission_client.dart';

void main() {
  group('TransmissionClient.stateFor', () {
    test('已完成的暂停任务是做种暂停，不是下载暂停', () {
      // Transmission 只有 TR_STATUS_STOPPED，不区分下完没下完；
      // 一律映射成 pausedDL 会让 100% 完成的做种任务在「做种中」里消失。
      expect(
        TransmissionClient.stateFor(status: 0, percentDone: 1.0),
        DownloadTaskState.pausedUP,
      );
    });

    test('未完成的暂停任务仍是下载暂停', () {
      expect(
        TransmissionClient.stateFor(status: 0, percentDone: 0.4),
        DownloadTaskState.pausedDL,
      );
    });

    test('缺少 percentDone 时按未完成处理', () {
      expect(
        TransmissionClient.stateFor(status: 0, percentDone: 0),
        DownloadTaskState.pausedDL,
      );
    });

    test('其余状态保持原有映射', () {
      expect(
        TransmissionClient.stateFor(status: 1, percentDone: 0),
        DownloadTaskState.queuedDL,
      );
      expect(
        TransmissionClient.stateFor(status: 2, percentDone: 0.5),
        DownloadTaskState.checkingDL,
      );
      expect(
        TransmissionClient.stateFor(status: 4, percentDone: 0.5),
        DownloadTaskState.downloading,
      );
      expect(
        TransmissionClient.stateFor(status: 5, percentDone: 1),
        DownloadTaskState.queuedUP,
      );
      expect(
        TransmissionClient.stateFor(status: 6, percentDone: 1),
        DownloadTaskState.uploading,
      );
      expect(
        TransmissionClient.stateFor(status: 99, percentDone: 0),
        DownloadTaskState.unknown,
      );
    });
  });
}
