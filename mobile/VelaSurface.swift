import UIKit

/// A UIKit renderer for frames produced by "ui pipe". The embedding
/// application owns transport and delivers complete frames on the main actor.
@available(iOS 15, *)
@MainActor public final class VelaSurface: UIView, UITextFieldDelegate, UITextViewDelegate, UIScrollViewDelegate {
    public var onEvent: (([String: Any]) -> Void)?
    private struct Frame: Decodable {
        let nodes: [Node]
        let effects: [[String]]
        let theme: Int
    }
    private struct Node: Decodable {
        let key, kind, parent, title, value, disabled, fill, tint: String
        let x, y, w, h, extent: CGFloat
        let style: [String: String]
    }
    private var mounted: [String: UIView] = [:]
    private var roles: [String: String] = [:]
    private var measuring = false
    private var size = CGSize.zero
    private var timers: [String: Timer] = [:]

    private func emit(_ action: Int, _ key: String, _ value: String = "") {
        guard !measuring else { return }
        onEvent?(["action": action, "key": key, "value": value,
                  "width": Int(bounds.width), "height": Int(bounds.height),
                  "reduced": UIAccessibility.isReduceMotionEnabled])
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != size && !bounds.isEmpty && onEvent != nil {
            size = bounds.size
            emit(4, "")
        }
    }

    private func color(_ raw: String?) -> UIColor? {
        guard let raw, [6, 8].contains(raw.count), let rgba = UInt32(raw, radix: 16) else { return nil }
        let rgb = raw.count == 6 ? rgba : rgba >> 8
        return UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                       blue: CGFloat(rgb & 255) / 255, alpha: raw.count == 6 ? 1 : CGFloat(rgba & 255) / 255)
    }

    private func create(_ n: Node) -> UIView {
        let key = n.key
        switch n.kind {
        case "action", "button", "primary", "choice", "select", "segments", "menu", "checkbox", "radio":
            return UIButton(type: .system)
        case "field", "password", "search":
            let t = UITextField()
            t.delegate = self
            t.borderStyle = .roundedRect
            t.isSecureTextEntry = n.kind == "password"
            t.addAction(UIAction { [weak self, weak t] _ in
                guard let t, t.markedTextRange == nil else { return }
                self?.emit(1, key, t.text ?? "")
            }, for: .editingChanged)
            return t
        case "editor":
            let t = UITextView()
            t.delegate = self
            return t
        case "scroll":
            let scroll = UIScrollView()
            if n.value == "virtual" { scroll.delegate = self }
            return scroll
        case "toggle":
            let t = UISwitch()
            t.addAction(UIAction { [weak self, weak t] _ in self?.emit(1, key, t?.isOn == true ? "1" : "0") }, for: .valueChanged)
            return t
        case "slider":
            let t = UISlider()
            t.addAction(UIAction { [weak self, weak t] _ in self?.emit(1, key, String(Int(t?.value ?? 0))) }, for: .valueChanged)
            return t
        case "meter", "progress": return UIProgressView()
        case "spinner": return UIActivityIndicatorView(style: .medium)
        case "label", "caption", "title", "type": return UILabel()
        case "canvas", "icon": return UIImageView()
        default:
            let view = UIView()
            if n.style["click"] != nil || n.style["modal"] != nil {
                let tap = UITapGestureRecognizer(target: self, action: #selector(activate(_:)))
                tap.cancelsTouchesInView = false
                view.addGestureRecognizer(tap)
            }
            return view
        }
    }

    @objc private func activate(_ tap: UITapGestureRecognizer) {
        guard let view = tap.view, let key = view.accessibilityIdentifier else { return }
        if view.accessibilityViewIsModal {
            if view.hitTest(tap.location(in: view), with: nil) === view { emit(7, key, "backdrop") }
        } else { emit(0, key) }
    }

    private func configure(_ b: UIButton, _ n: Node, _ font: UIFont) {
        let key = n.key
        let choices = ["choice","menu","select","segments"].contains(n.kind)
        let check = ["checkbox","radio"].contains(n.kind)
        let items = (n.kind == "menu" ? n.value : n.title).components(separatedBy: "\n")
        let current = Int(n.value) ?? -1
        var config = UIButton.Configuration.plain()
        config.baseForegroundColor = color(n.tint) ?? .label
        config.contentInsets = .init(top: 0, leading: 3, bottom: 0, trailing: 3)
        config.imagePadding = 6
        let label = choices && items.indices.contains(current) ? items[current] : n.title
        if n.style["text"] != "hidden" {
            var text = AttributedString(label)
            text.font = font
            config.attributedTitle = text
        }
        var image = n.kind == "action" ? n.value : ""
        if check { image = n.value == "-1" ? "minus.square.fill" : n.value == "1" ? "checkmark.square.fill" : "square" }
        if choices {
            image = "chevron.down"
            config.imagePlacement = .trailing
            b.menu = UIMenu(children: items.enumerated().map { i, label in
                let mask = Array(n.style["disabledItems"] ?? "")
                let disabled = mask.indices.contains(i) && mask[i] == "1"
                return UIAction(title: label, attributes: disabled ? .disabled : [], state: i == current ? .on : .off) { [weak self] _ in
                    self?.emit(n.kind == "menu" ? 8 : 1, key, String(i))
                }
            })
            b.showsMenuAsPrimaryAction = true
        } else {
            b.addAction(UIAction(identifier: .init("vela.activate")) { [weak self] _ in
                self?.emit(check ? 1 : 0, key, check ? (current == 1 ? "0" : "1") : "")
            }, for: .touchUpInside)
        }
        if !image.isEmpty { config.image = UIImage(systemName: image) }
        config.preferredSymbolConfigurationForImage = .init(pointSize: 13)
        b.contentHorizontalAlignment = n.style["text"] == "left" ? .leading : .center
        b.configuration = config
        b.titleLabel?.lineBreakMode = .byTruncatingTail
    }

    private func picture(_ n: Node) -> UIImage? {
        guard n.w > 0 && n.h > 0 else { return nil }
        return UIGraphicsImageRenderer(size: .init(width:n.w,height:n.h)).image { ctx in
            let c = ctx.cgContext
            c.scaleBy(x:n.w/1000,y:n.h/1000)
            for line in n.value.split(separator:"\n") {
                let fields = line.split(separator:" ")
                guard fields.count >= 6, let ink = color(String(fields[1])) else { continue }
                let a = fields.dropFirst(2).compactMap { Double($0).map { CGFloat($0) } }
                guard a.count >= 4 else { continue }
                c.setFillColor(ink.cgColor)
                c.setStrokeColor(ink.cgColor)
                let rect = CGRect(x:a[0],y:a[1],width:a[2],height:a[3])
                if fields[0] == "E" { c.fillEllipse(in:rect) }
                else if fields[0] == "R" { c.fill(rect) }
                else {
                    c.move(to:CGPoint(x:a[0],y:a[1]))
                    for i in stride(from:2,to:a.count-1,by:2) { c.addLine(to:CGPoint(x:a[i],y:a[i+1])) }
                    if fields[0] == "L" { c.setLineWidth(1500/n.w); c.strokePath() }
                    else { c.fillPath() }
                }
            }
        }
    }

    public func present(_ data: Data) throws {
        let frame = try JSONDecoder().decode(Frame.self, from: data)
        measuring = true
        defer { measuring = false }
        overrideUserInterfaceStyle = UIUserInterfaceStyle(rawValue: frame.theme) ?? .unspecified
        let live = Set(frame.nodes.map(\.key))
        for key in Array(mounted.keys) where !live.contains(key) {
            mounted.removeValue(forKey: key)?.removeFromSuperview()
            roles[key] = nil
        }
        for n in frame.nodes {
            if roles[n.key] != n.kind {
                mounted[n.key]?.removeFromSuperview()
                mounted[n.key] = create(n)
                roles[n.key] = n.kind
            }
            guard let v = mounted[n.key] else { continue }
            let parent = mounted[n.parent] ?? self
            if v.superview !== parent { parent.addSubview(v) }
            parent.bringSubviewToFront(v)
            v.frame = CGRect(x:n.x,y:n.y,width:n.w,height:n.h)
            v.isHidden = v.bounds.isEmpty
            v.accessibilityIdentifier = n.key
            v.accessibilityLabel = n.style["label"] ?? n.title
            v.accessibilityViewIsModal = n.style["modal"] != nil
            v.accessibilityLanguage = n.style["locale"]
            v.accessibilityElementsHidden = n.style["decorative"] != nil
            if n.style["level"] != nil { v.accessibilityTraits.insert(.header) }
            (v as? UIControl)?.isEnabled = n.disabled.isEmpty
            v.backgroundColor = color(n.fill) ?? .clear
            v.layer.cornerRadius = CGFloat(Double(n.style["radius"] ?? "0") ?? 0)
            v.layer.borderColor = color(n.style["border"])?.cgColor
            v.layer.borderWidth = n.style["border"] == nil ? 0 : 1
            v.clipsToBounds = true
            let font = UIFont.systemFont(ofSize:CGFloat(Double(n.style["points"] ?? "14") ?? 14),
                                         weight:n.style["face"] == "bold" ? .bold : .medium)
            switch v {
            case let b as UIButton: configure(b,n,font)
            case let t as UITextField:
                t.placeholder = n.title
                if n.kind != "password", t.markedTextRange == nil && t.text != n.value { t.text = n.value }
            case let t as UITextView:
                t.font = .systemFont(ofSize: n.style["reading"] != nil ? 16 : 14)
                t.isEditable = n.disabled.isEmpty
                if t.markedTextRange == nil && t.text != n.value { t.text = n.value }
            case let l as UILabel:
                l.text = n.title
                l.font = font
                l.textColor = color(n.tint) ?? .label
                l.textAlignment = n.style["text"] == "center" ? .center : .natural
            case let s as UIScrollView: s.contentSize = .init(width:n.w,height:max(n.h,n.extent))
            case let s as UISwitch: s.isOn = n.value == "1"
            case let s as UISlider: s.maximumValue = 100; s.value = Float(n.value) ?? 0
            case let bar as UIProgressView: bar.progress = (Float(n.value) ?? 0)/100
            case let spinner as UIActivityIndicatorView: spinner.startAnimating()
            case let image as UIImageView: image.image = n.kind == "icon" ? UIImage(systemName:n.value) : picture(n)
            default: break
            }
        }
        for effect in frame.effects where effect.count == 3 {
            let key = effect[1]
            switch effect[0] {
            case "focus": mounted[key]?.becomeFirstResponder()
            case "scroll": (mounted[key] as? UIScrollView)?.setContentOffset(CGPoint(x:0,y:Int(effect[2]) ?? 0), animated:false)
            case "axFocus": UIAccessibility.post(notification:.layoutChanged, argument:mounted[key])
            case "announce": UIAccessibility.post(notification:.announcement,argument:effect[2])
            case "cancel": timers.removeValue(forKey:key)?.invalidate()
            case "after":
                timers[key]?.invalidate()
                timers[key] = Timer.scheduledTimer(withTimeInterval:(Double(effect[2]) ?? 0)/1000, repeats:false) { [weak self] _ in
                    Task { @MainActor in self?.emit(3,key) }
                }
            default: break
            }
        }
    }
    public func textFieldShouldReturn(_ field: UITextField) -> Bool {
        emit(2,field.accessibilityIdentifier ?? "",field.text ?? "")
        return true
    }
    public func textViewDidChange(_ view: UITextView) {
        if view.markedTextRange == nil { emit(1, view.accessibilityIdentifier ?? "", view.text) }
    }
    public func scrollViewDidScroll(_ scroll: UIScrollView) {
        if !(scroll is UITextView) { emit(6, scroll.accessibilityIdentifier ?? "", String(Int(max(0,scroll.contentOffset.y)))) }
    }
}
