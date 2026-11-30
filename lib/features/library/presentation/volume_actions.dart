/// Entry point kept for existing imports; the account-bound operations live
/// in the application layer.
library;

export '../application/series_actions.dart'
    show markResumeBook, markVolumes, progressMark, queueVolumeDownloads;
