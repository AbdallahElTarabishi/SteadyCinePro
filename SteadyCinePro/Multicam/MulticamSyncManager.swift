import Foundation
import MultipeerConnectivity
import UIKit
import Combine

enum MulticamRole: String, CaseIterable, Identifiable {
    case camera = "Camera Node"
    case director = "Director Monitor"

    var id: String { rawValue }
}

enum MulticamCommand: Codable {
    case toggleRecord
    case setISO(Float)
    case setWB(Float)
    case recenterGimbal
}

@MainActor
final class MulticamSyncManager: NSObject, ObservableObject {
    @Published var isActive: Bool = false
    @Published var role: MulticamRole = .camera
    @Published var connectedPeers: [String] = []
    @Published var remotePreviewImage: UIImage? = nil

    var onRemoteCommand: ((MulticamCommand) -> Void)?

    private let serviceType = "steadycine-cam"
    private var peerID = MCPeerID(displayName: UIDevice.current.name)
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var lastFrameSentAt: Date = .distantPast

    func start(role: MulticamRole) {
        stop()
        self.role = role
        isActive = true

        let session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
        self.session = session

        if role == .camera {
            let adv = MCNearbyServiceAdvertiser(peer: peerID, discoveryInfo: ["role": "camera"], serviceType: serviceType)
            adv.delegate = self
            adv.startAdvertisingPeer()
            self.advertiser = adv
        } else {
            let brw = MCNearbyServiceBrowser(peer: peerID, serviceType: serviceType)
            brw.delegate = self
            brw.startBrowsingForPeers()
            self.browser = brw
        }
    }

    func stop() {
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        session?.disconnect()
        advertiser = nil
        browser = nil
        session = nil
        connectedPeers.removeAll()
        remotePreviewImage = nil
        isActive = false
    }

    func sendCommand(_ command: MulticamCommand) {
        guard let session, !session.connectedPeers.isEmpty,
              let data = try? JSONEncoder().encode(command) else { return }
        try? session.send(data, toPeers: session.connectedPeers, with: .reliable)
    }

    func broadcastPreview(ciImage: CIImage, context: CIContext) {
        guard isActive, role == .camera,
              let session, !session.connectedPeers.isEmpty else { return }
        let now = Date()
        guard now.timeIntervalSince(lastFrameSentAt) >= 0.12 else { return } // ~8fps monitor feed
        lastFrameSentAt = now

        let scale: CGFloat = 320.0 / max(1, ciImage.extent.width)
        let small = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        if let cg = context.createCGImage(small, from: small.extent) {
            let uiImg = UIImage(cgImage: cg)
            if let jpeg = uiImg.jpegData(compressionQuality: 0.45) {
                try? session.send(jpeg, toPeers: session.connectedPeers, with: .unreliable)
            }
        }
    }
}

extension MulticamSyncManager: MCSessionDelegate, MCNearbyServiceAdvertiserDelegate, MCNearbyServiceBrowserDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        let names = session.connectedPeers.map(\.displayName)
        Task { @MainActor in
            self.connectedPeers = names
        }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        if let cmd = try? JSONDecoder().decode(MulticamCommand.self, from: data) {
            Task { @MainActor in
                self.onRemoteCommand?(cmd)
            }
            return
        }
        if let img = UIImage(data: data) {
            Task { @MainActor in
                self.remotePreviewImage = img
            }
        }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        Task { @MainActor in
            invitationHandler(true, self.session)
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        Task { @MainActor in
            guard let session = self.session else { return }
            browser.invitePeer(peerID, to: session, withContext: nil, timeout: 10)
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {}
}
