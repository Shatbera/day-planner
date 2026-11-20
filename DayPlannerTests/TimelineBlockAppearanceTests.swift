import Observation
import SwiftUI
import UIKit
import XCTest
@testable import DayPlanner

@MainActor
final class TimelineBlockAppearanceTests: XCTestCase {
    func testHostedBlockFollowsPageAppearanceWithoutRecreation() async throws {
        try await exerciseAppearanceChanges(whileHidden: false)
    }

    func testHostedBlockReceivesCurrentAppearanceWhenShownAgain() async throws {
        try await exerciseAppearanceChanges(whileHidden: true)
    }

    private func exerciseAppearanceChanges(whileHidden: Bool) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let previousKeyWindow = scene.keyWindow
        let state = AppearanceState()
        let controller = UIHostingController(rootView: Harness(state: state))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        // The embedded SwiftUI host must follow its page, not fall back to the window's traits.
        window.overrideUserInterfaceStyle = .dark
        defer {
            window.isHidden = true
            window.rootViewController = nil
            previousKeyWindow?.makeKey()
        }

        var identities: [UUID] = []
        let ready = expectation(description: "Initial dark block is mounted")
        state.didObserve = { scheme, identity in
            if scheme == .dark, identities.isEmpty {
                identities.append(identity)
                ready.fulfill()
            }
        }
        window.makeKeyAndVisible()
        await fulfillment(of: [ready], timeout: 3)
        let block = try XCTUnwrap(findBlock(in: controller))
        for scheme in [ColorScheme.light, .dark, .light] {
            let observed = expectation(description: "Hosted block receives \(scheme)")
            var fulfilled = false
            state.didObserve = { actualScheme, identity in
                guard actualScheme == scheme, !fulfilled else { return }
                fulfilled = true
                identities.append(identity)
                observed.fulfill()
            }
            if whileHidden { window.isHidden = true }
            state.colorScheme = scheme
            window.makeKeyAndVisible()
            await fulfillment(of: [observed], timeout: 3)
            XCTAssertTrue(findBlock(in: controller) === block)
            XCTAssertEqual(block.children.first?.overrideUserInterfaceStyle, scheme == .dark ? .dark : .light)
        }

        XCTAssertEqual(identities.count, 4)
        XCTAssertEqual(Set(identities).count, 1, "Appearance updates must not recreate the block")
    }

    private func findBlock(in controller: UIViewController) -> TimelineBlockDragArea<Probe>.BlockController? {
        if let block = controller as? TimelineBlockDragArea<Probe>.BlockController { return block }
        for child in controller.children {
            if let block = findBlock(in: child) { return block }
        }
        return nil
    }

    @Observable
    fileprivate final class AppearanceState {
        var colorScheme = ColorScheme.dark
        var didObserve: ((ColorScheme, UUID) -> Void)?
    }

    private struct Harness: View {
        let state: AppearanceState

        var body: some View {
            TimelineBlockDragArea(canvasBottom: 100, onChanged: { _ in }, onEnded: { _ in }, onCancelled: {}) {
                Probe(state: state)
            }
            .frame(width: 280, height: 80)
            .environment(\.colorScheme, state.colorScheme)
        }
    }

    private struct Probe: View {
        @Environment(\.colorScheme) private var colorScheme
        @State private var identity = UUID()
        let state: AppearanceState

        var body: some View {
            Color.clear
                .onChange(of: colorScheme, initial: true) {
                    state.didObserve?(colorScheme, identity)
                }
        }
    }
}
