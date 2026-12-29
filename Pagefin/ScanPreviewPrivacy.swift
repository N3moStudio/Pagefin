import UIKit

/// One instance per Pagefin scene. Cover the window itself so a presented
/// editor is protected too. No snapshot, second window or focus change.
@MainActor
final class ScanPreviewPrivacy {
    nonisolated static let preference = "hideScanPreview"
    private let defaults: UserDefaults
    private weak var content: UIView?
    private weak var cover: UIView?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func becameActive(in host: UIView?) {
        cover?.removeFromSuperview()
        cover = nil
        if let host { content = host }
    }

    func resignActive(in host: UIView?) {
        guard defaults.object(forKey: Self.preference) as? Bool ?? true else {
            cover?.removeFromSuperview()
            cover = nil
            return
        }
        // The normal key window can disappear or change during a system
        // prompt. Prefer the Pagefin content view recorded while active.
        if content == nil { content = host }
        guard let content else { return }
        let shield = cover ?? makeCover()
        UIView.performWithoutAnimation {
            shield.frame = content.bounds
            if shield.superview === content {
                content.bringSubviewToFront(shield)
            } else {
                content.addSubview(shield)
            }
            shield.layoutIfNeeded()
        }
        cover = shield
    }

    func disconnect() {
        cover?.removeFromSuperview()
        cover = nil
        content = nil
    }

    private func makeCover() -> UIView {
        let shield = UIView()
        shield.backgroundColor = .systemBackground
        shield.isOpaque = true
        shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        shield.isUserInteractionEnabled = false
        shield.accessibilityElementsHidden = true

        let icon = UIImageView(image: UIImage(named: "Crease"))
        icon.layer.cornerRadius = 16
        icon.layer.cornerCurve = .continuous
        icon.clipsToBounds = true
        let title = UILabel()
        title.text = "Pagefin"
        title.font = .preferredFont(forTextStyle: .headline)
        title.textColor = .label
        title.adjustsFontForContentSizeCategory = true
        let brand = UIStackView(arrangedSubviews: [icon, title])
        brand.axis = .vertical
        brand.alignment = .center
        brand.spacing = 12
        brand.translatesAutoresizingMaskIntoConstraints = false
        shield.addSubview(brand)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 72),
            icon.heightAnchor.constraint(equalTo: icon.widthAnchor),
            brand.centerXAnchor.constraint(equalTo: shield.centerXAnchor),
            brand.centerYAnchor.constraint(equalTo: shield.centerYAnchor),
        ])
        return shield
    }
}
