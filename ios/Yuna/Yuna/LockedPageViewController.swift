import SwiftUI
import UIKit

struct LockedPageViewController<Content: View>: UIViewControllerRepresentable {

    let pages: [Content]
    @Binding var currentPage: Int

    func makeUIViewController(context: Context) -> UIPageViewController {
        let pvc = UIPageViewController(
            transitionStyle: .scroll,
            navigationOrientation: .horizontal
        )

        pvc.dataSource = nil          // 🔒 SWIPE KAPALI
        pvc.delegate = context.coordinator
        

        let host = UIHostingController(rootView: pages[0])
        host.view.backgroundColor = .clear
        pvc.setViewControllers([host], direction: .forward, animated: false)

        return pvc
    }

    func updateUIViewController(
        _ uiViewController: UIPageViewController,
        context: Context
    ) {
        let host = UIHostingController(rootView: pages[currentPage])
        host.view.backgroundColor = .clear
        
        uiViewController.setViewControllers(
            [host],
            direction: .forward,
            animated: true
        )
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class Coordinator: NSObject, UIPageViewControllerDelegate {
        let parent: LockedPageViewController
        init(_ parent: LockedPageViewController) {
            self.parent = parent
        }
    }
}
