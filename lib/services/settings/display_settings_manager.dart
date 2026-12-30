import 'package:flutter/foundation.dart';

import '../../models/app_models.dart';
import '../storage/storage_service.dart';

class DisplaySettingsManager extends ChangeNotifier {
  final StorageService _storageService;

  bool _showCoverImages = true;
  bool _maskSiteUserId = false;
  TorrentSwipeMode _torrentSwipeMode = TorrentSwipeMode.revealButtons;
  DetailActionsMode _detailActionsMode = DetailActionsMode.floating;
  Set<String> _visibleTags = Set.unmodifiable(
    TagType.values.map((tag) => tag.name),
  );
  bool _isLoading = true;

  DisplaySettingsManager(this._storageService) {
    _loadSettings();
  }

  bool get showCoverImages => _showCoverImages;
  bool get maskSiteUserId => _maskSiteUserId;
  TorrentSwipeMode get torrentSwipeMode => _torrentSwipeMode;
  DetailActionsMode get detailActionsMode => _detailActionsMode;
  Set<String> get visibleTags => _visibleTags;
  bool get isLoading => _isLoading;

  Future<void> setShowCoverImages(bool value) async {
    if (_showCoverImages == value) return;

    await _storageService.saveShowCoverImages(value);
    _showCoverImages = value;
    notifyListeners();
  }

  Future<void> setMaskSiteUserId(bool value) async {
    if (_maskSiteUserId == value) return;

    await _storageService.saveMaskSiteUserId(value);
    _maskSiteUserId = value;
    notifyListeners();
  }

  Future<void> setTorrentSwipeMode(TorrentSwipeMode value) async {
    if (_torrentSwipeMode == value) return;

    await _storageService.saveTorrentSwipeMode(value);
    _torrentSwipeMode = value;
    notifyListeners();
  }

  Future<void> setDetailActionsMode(DetailActionsMode value) async {
    if (_detailActionsMode == value) return;

    await _storageService.saveDetailActionsMode(value);
    _detailActionsMode = value;
    notifyListeners();
  }

  Future<void> setVisibleTags(Set<String> tags) async {
    final nextTags = Set<String>.unmodifiable(tags);
    if (setEquals(_visibleTags, nextTags)) return;

    await _storageService.saveVisibleTags(nextTags.toList());
    _visibleTags = nextTags;
    notifyListeners();
  }

  Future<void> _loadSettings() async {
    try {
      _showCoverImages = await _storageService.loadShowCoverImages();
    } catch (_) {
      _showCoverImages = true;
    }
    try {
      _maskSiteUserId = await _storageService.loadMaskSiteUserId();
    } catch (_) {
      _maskSiteUserId = false;
    }
    try {
      _torrentSwipeMode = await _storageService.loadTorrentSwipeMode();
    } catch (_) {
      _torrentSwipeMode = TorrentSwipeMode.revealButtons;
    }
    try {
      _detailActionsMode = await _storageService.loadDetailActionsMode();
    } catch (_) {
      _detailActionsMode = DetailActionsMode.floating;
    }
    try {
      await _storageService.loadVisibleTags();
      _visibleTags = Set.unmodifiable(_storageService.visibleTags);
    } catch (_) {
      _visibleTags = Set.unmodifiable(TagType.values.map((tag) => tag.name));
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
