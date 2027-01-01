import SwiftUI

public enum TVDiscoveryGridHelper {
    public static let defaultColumnsCount = 6

    public static func makeColumns(
        count: Int = defaultColumnsCount,
        spacing: CGFloat = 32
    ) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: spacing), count: count)
    }

    public enum PendingRowResolution: Equatable {
        case clearPending
        case waitForMore
        case focusDrama(String)
    }

    public static func resolvePendingNextRow(
        after id: String?,
        focusedDramaId: String?,
        items: [Drama],
        columnsCount: Int = defaultColumnsCount,
        hasMore: Bool,
        errorMessage: String?
    ) -> PendingRowResolution {
        guard let id,
              focusedDramaId == id,
              let index = items.firstIndex(where: { $0.id == id }) else {
            return .clearPending
        }
        let nextRow = (index / columnsCount + 1) * columnsCount
        guard nextRow < items.count else {
            return (!hasMore || errorMessage != nil) ? .clearPending : .waitForMore
        }
        let nextID = items[min(index + columnsCount, items.count - 1)].id
        return .focusDrama(nextID)
    }
}

@MainActor
public final class TVDebouncedSelectionCoordinator {
    private var task: Task<Void, Never>?

    public init() {}

    public func schedule(
        delayNanoseconds: UInt64 = 200_000_000,
        action: @escaping @MainActor () -> Void
    ) {
        cancel()
        task = Task { @MainActor in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            guard !Task.isCancelled else { return }
            action()
        }
    }

    public func cancel() {
        task?.cancel()
        task = nil
    }
}
