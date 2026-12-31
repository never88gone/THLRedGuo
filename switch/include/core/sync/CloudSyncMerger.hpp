#pragma once

#include <cstdint>

#include "core/sync/WebDavPayloadCodec.hpp"

namespace thl {

class CloudSyncMerger {
public:
    static SyncSnapshotPayload merge(const SyncSnapshotPayload& local,
                                     const SyncSnapshotPayload* remote,
                                     const SyncSnapshotPayload* base,
                                     int64_t nowMs);
};

}
