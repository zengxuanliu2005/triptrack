import SwiftUI
import TripCore
import UIKit

/// Ordinary scrolling below the next stop. Above it there are two resting
/// positions. Map gestures are handled by a separate view, outside the list.
struct DayScroll: UIViewControllerRepresentable {
    let model: TravelModel
    let session: MoveSession
    var identity: String
    @Binding var pose: DayPose
    var historyCount: Int
    var list: AnyView
    var history: AnyView
    var map: AnyView

    func makeUIViewController(context: Context) -> Controller {
        let c = Controller()
        c.loadViewIfNeeded()
        session.attach(to: c.scroll, model: model)
        return c
    }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.update(self)
    }

    final class Controller: UIViewController, UIScrollViewDelegate {
        let scroll = UIScrollView()
        private let front = UIHostingController(rootView: AnyView(EmptyView()))
        private let earlier = UIHostingController(rootView: AnyView(EmptyView()))
        private let chart = UIHostingController(rootView: AnyView(EmptyView()))
        private let viewport = UIView()
        private var pose: Binding<DayPose>?
        private var identity = ""
        private var count = 0
        private var start: CGFloat = 0
        private var mapHeight: CGFloat = 0
        private var middleHeight: CGFloat = 0
        private var pastHeight: CGFloat = 0
        private var rest: DayPose = .focus
        private var reset = true
        private var snapping: DayPose?

        override func viewDidLoad() {
            super.viewDidLoad()
            scroll.delegate = self
            scroll.contentInsetAdjustmentBehavior = .never
            scroll.alwaysBounceVertical = true
            scroll.showsVerticalScrollIndicator = false
            scroll.scrollsToTop = false
            scroll.delaysContentTouches = true
            view.addSubview(scroll)
            viewport.clipsToBounds = true
            view.addSubview(viewport)
            for host in [front, earlier, chart] {
                host.safeAreaRegions = []
                host.view.backgroundColor = .clear
                addChild(host)
                (host === chart ? viewport : scroll).addSubview(host.view)
                host.didMove(toParent: self)
            }
        }

        func update(_ input: DayScroll) {
            loadViewIfNeeded()
            pose = input.$pose
            if identity != input.identity {
                identity = input.identity
                rest = input.pose
                snapping = nil
                reset = true
            } else if snapping == nil && !scroll.isDragging && !scroll.isDecelerating && rest != input.pose {
                rest = input.pose
                reset = true
            }
            count = input.historyCount
            front.rootView = AnyView(
                input.list.fixedSize(horizontal: false, vertical: true).frame(maxHeight: .infinity, alignment: .top))
            earlier.rootView = input.history
            chart.rootView = input.map
            view.setNeedsLayout()
        }

        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            let w = view.bounds.width
            let h = view.bounds.height
            guard w > 0 && h > 0 else { return }
            let resized = scroll.frame.size != view.bounds.size
            let listOffset = max(0, scroll.contentOffset.y)
            scroll.frame = view.bounds
            let size = front.sizeThatFits(in: CGSize(width: w, height: UIView.layoutFittingCompressedSize.height))
            let content = max(ceil(size.height), h)
            front.view.frame = CGRect(x: 0, y: 0, width: w, height: content)
            scroll.contentSize = CGSize(width: w, height: content)
            mapHeight = max(112, h - 258)
            middleHeight = min(mapHeight * 0.62, h * 0.295)
            pastHeight = min(CGFloat(count) * 78, middleHeight * 0.68)
            earlier.view.frame = CGRect(x: 0, y: -pastHeight, width: w, height: pastHeight)
            chart.view.frame = CGRect(x: 0, y: 0, width: w, height: mapHeight)
            scroll.contentInset = UIEdgeInsets(top: mapHeight, left: 0, bottom: 0, right: 0)
            if reset || (resized && !scroll.isDragging && !scroll.isDecelerating) {
                let top = rest == .focus && !reset ? min(listOffset, content - h) : position(rest)
                reset = false
                scroll.setContentOffset(CGPoint(x: 0, y: top), animated: false)
            }
            reveal()
        }

        private func position(_ p: DayPose) -> CGFloat {
            p == .map ? -mapHeight : p == .overview ? -middleHeight : p == .history ? -pastHeight : 0
        }
        private func reveal() {
            let amount = min(mapHeight, max(0, -scroll.contentOffset.y))
            let percent = min(1, max(0, (amount - pastHeight) / max(1, middleHeight - pastHeight)))
            viewport.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: amount)
            let desired = (amount <= middleHeight && amount > 0) ? middleHeight : mapHeight
            if chart.view.frame.height != desired {
                chart.view.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: desired)
            }
            viewport.alpha = percent
            viewport.isUserInteractionEnabled = percent > 0.96
            earlier.view.alpha = 1 - percent
            earlier.view.accessibilityElementsHidden = amount < 1 || percent > 0.5
            viewport.accessibilityElementsHidden = percent < 0.5
        }
        func scrollViewDidScroll(_ scrollView: UIScrollView) { reveal() }
        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            start = scroll.contentOffset.y
            snapping = nil
        }
        func scrollViewWillEndDragging(
            _ scrollView: UIScrollView, withVelocity velocity: CGPoint,
            targetContentOffset target: UnsafeMutablePointer<CGPoint>
        ) {
            let y = DayPose.target(
                start: start, offset: scroll.contentOffset.y, velocity: velocity.y,
                history: pastHeight, map: mapHeight, proposed: target.pointee.y, middle: middleHeight)
            target.pointee.y = y
            snapping = y == -mapHeight ? .map : y == -middleHeight ? .overview : y < 0 ? .history : .focus
        }
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { settle() }
        }
        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settle() }
        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) { settle() }
        private func settle() {
            guard let destination = snapping, !scroll.isDragging else { return }
            let target = position(destination)
            if (destination != .focus || scroll.contentOffset.y < 0) && abs(scroll.contentOffset.y - target) > 1 {
                scroll.setContentOffset(CGPoint(x: 0, y: target), animated: true)
                return
            }
            snapping = nil
            rest = destination
            if pose?.wrappedValue != destination { pose?.wrappedValue = destination }
        }
    }
}
