import SwiftUI
import TripCore
import UIKit

@MainActor final class DaySwipe: NSObject, ObservableObject, UIGestureRecognizerDelegate {
    @Published var active: FieldStop?
    @Published var offset: CGFloat = 0
    private weak var moves: MoveSession?
    private weak var model: TravelModel?
    private var width: CGFloat = 0
    private var initial: CGFloat = 0
    private var backgroundDay: String?

    func attach(_ scroll: UIScrollView, to session: MoveSession, model: TravelModel) {
        self.model = model
        moves = session
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        scroll.addGestureRecognizer(pan)
        scroll.panGestureRecognizer.require(toFail: pan)
    }
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view, let window = view.window,
            moves?.item == nil
        else { return false }
        let v = pan.velocity(in: view)
        let origin = pan.location(in: window).x - pan.translation(in: window).x
        return origin > 20 && abs(v.x) > 2 * abs(v.y)
    }
    func close() {
        active = nil
        offset = 0
        initial = 0
        backgroundDay = nil
    }
    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        guard let scroll = pan.view, let model, let window = scroll.window, let moves, moves.item == nil else {
            close()
            return
        }
        let shift = pan.translation(in: window)
        switch pan.state {
        case .began:
            let here = pan.location(in: window)
            let origin = CGPoint(x: here.x - shift.x, y: here.y - shift.y)
            let markers = moves.targets.allObjects.filter {
                $0.window === window && $0.item != nil && $0.item?.day == model.dayID
            }
            let hit = markers.first { $0.boundsInWindow.contains(origin) }
            let previous = active?.id == hit?.item?.id ? offset : 0
            close()
            active = hit?.item
            initial = previous
            width = hit?.boundsInWindow.width ?? scroll.bounds.width
            backgroundDay = model.dayID
        case .changed:
            guard active != nil else { return }
            // A swipe can only expose the button. Even an overdrag must go through the confirmation.
            offset = max(-82, min(82, initial + shift.x))
        case .ended:
            guard backgroundDay == model.dayID else {
                close()
                return
            }
            let decision = SwipeResult.evaluate(
                card: active != nil, width: width, x: shift.x, y: shift.y)
            if let item = active {
                guard let state = model.state, state.itinerary(item.day).contains(item),
                    initial == 0 || initial * shift.x > 0
                else {
                    close()
                    return
                }
                switch decision {
                case .revealDelete, .revealSkip:
                    withAnimation(.snappy(duration: 0.2)) { offset = decision == .revealSkip ? 82 : -82 }
                default: close()
                }
            } else if let days = model.state?.plan.days, let i = days.firstIndex(where: { $0.id == model.dayID }) {
                let step = decision == .nextDay ? 1 : decision == .previousDay ? -1 : 0
                if step != 0 && days.indices.contains(i + step) {
                    model.toast = nil
                    model.completion = nil
                    model.dayID = days[i + step].id
                }
                close()
            }
        default: close()
        }
    }
}

struct SwipeBox<Content: View>: View {
    let item: FieldStop
    @ObservedObject var slide: DaySwipe
    let prompt: (StopPrompt) -> Void
    @ViewBuilder let content: () -> Content
    var body: some View {
        let offset = slide.active?.id == item.id ? slide.offset : 0
        let left = offset < 0
        ZStack(alignment: left ? .trailing : .leading) {
            content()
                .overlay {
                    if offset != 0 { Color.clear.contentShape(Rectangle()).onTapGesture { slide.close() } }
                }
                .offset(x: offset)
                .background(alignment: left ? .trailing : .leading) {
                    if offset != 0 {
                        Button {
                            slide.close()
                            prompt(StopPrompt(item: item, deleting: left))
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: left ? "trash" : "forward.end.fill")
                                Text(left ? "删除" : "跳过").font(
                                    .subheadline.weight(.semibold))
                            }.foregroundStyle(.white).frame(width: max(1, abs(offset))).frame(maxHeight: .infinity)
                                .background(left ? Color.red : Color.blue).clipped()
                        }.buttonStyle(.plain)
                    }
                }
        }.clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
    }
}
