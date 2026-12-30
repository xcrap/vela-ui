import UIKit

/// A development host for ui web. Keep event order even while a request is in flight.
@available(iOS 15, *)
@MainActor public final class VelaViewController: UIViewController {
    public let surface = VelaSurface()
    private let endpoint: URL
    private let client = URLSession(configuration: .ephemeral)
    private var version: Int?
    private var pending: [[String: Any]] = []
    private var busy = false
    public var onFailure: ((Error) -> Void)?

    public init?(session: URL) {
        guard session.scheme == "http", session.host == "127.0.0.1", session.port != nil,
              session.user == nil, session.password == nil, session.path.count > 1 else { return nil }
        endpoint = session.appendingPathComponent("state")
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        surface.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(surface)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            surface.topAnchor.constraint(equalTo: safe.topAnchor),
            surface.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            surface.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            surface.trailingAnchor.constraint(equalTo: safe.trailingAnchor)
        ])
        surface.onEvent = { [weak self] event in
            self?.pending.append(event)
            self?.drain()
        }
        drain()
    }

    private func drain() {
        guard !busy, version == nil || !pending.isEmpty else { return }
        busy = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.busy = false }
            do {
                repeat {
                    var request = URLRequest(url: self.endpoint, timeoutInterval: 8)
                    if let version = self.version {
                        var event = self.pending.removeFirst()
                        event["version"] = version
                        request.httpMethod = "POST"
                        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                        request.setValue("http://127.0.0.1:\(self.endpoint.port!)", forHTTPHeaderField: "Origin")
                        request.httpBody = try JSONSerialization.data(withJSONObject: event)
                    }
                    let (data, reply) = try await self.client.data(for: request)
                    guard let http = reply as? HTTPURLResponse, [200,409].contains(http.statusCode),
                          let frame = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let next = frame["version"] as? Int else { throw URLError(.badServerResponse) }
                    if http.statusCode == 409 { self.pending.removeAll() }
                    self.version = next
                    try self.surface.present(data)
                } while !self.pending.isEmpty
            } catch {
                self.pending.removeAll()
                self.version = nil
                self.onFailure?(error)
            }
        }
    }
}
